/**
 * ============================================================================
 * NOTIFICATION & BROADCAST CENTER VERIFICATION SUITE (OFFLINE / DETERMINISTIC)
 * ============================================================================
 * Zero real broadcasts, zero emails, zero Production DB connections or mutations.
 * Verifies all 16 acceptance & security cases across:
 *   1. Real TypeScript URL allowlist validator (`src/utils/broadcastLinks.ts`)
 *   2. PostgreSQL migration schema, RLS, triggers, idempotency & RPC contracts
 *      (`supabase/migrations/20261213_notification_and_broadcast_center.sql`)
 *   3. React Admin, Navbar Dropdown, App routing & NotificationsModal contracts
 *   4. Deterministic state-machine simulation for lifecycle, delivery & privacy
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {
  detectPlatformFromHost,
  getSupportedPlatformLabel,
  validateBroadcastLink,
} from '../src/utils/broadcastLinks.ts';

const rootDir = process.cwd();
const migrationSql = fs.readFileSync(
  path.join(rootDir, 'supabase', 'migrations', '20261213_notification_and_broadcast_center.sql'),
  'utf8'
);
const adminBroadcastTsx = fs.readFileSync(
  path.join(rootDir, 'admin', 'src', 'console', 'NotificationBroadcastCenter.tsx'),
  'utf8'
);
const adminConsoleTsx = fs.readFileSync(
  path.join(rootDir, 'admin', 'src', 'console', 'AdminConsole.tsx'),
  'utf8'
);
const notificationsModalTsx = fs.readFileSync(
  path.join(rootDir, 'src', 'components', 'NotificationsModal.tsx'),
  'utf8'
);
const navbarTsx = fs.readFileSync(
  path.join(rootDir, 'src', 'components', 'Navbar.tsx'),
  'utf8'
);
const appTsx = fs.readFileSync(
  path.join(rootDir, 'src', 'App.tsx'),
  'utf8'
);
const lotteryContextTsx = fs.readFileSync(
  path.join(rootDir, 'src', 'context', 'LotteryContext.tsx'),
  'utf8'
);

// ---------------------------------------------------------------------------
// Stateful Offline Behavioral Simulator (mirrors SQL RPC + trigger behavior)
// ---------------------------------------------------------------------------
class NotificationSystemSimulator {
  constructor() {
    this.users = new Map([
      ['admin-1', { id: 'admin-1', isAdmin: true, username: 'super_admin' }],
      ['user-a', { id: 'user-a', isAdmin: false, username: 'alice' }],
      ['user-b', { id: 'user-b', isAdmin: false, username: 'bob' }],
    ]);
    this.broadcasts = new Map();
    this.threads = new Map();
    this.messages = [];
    this.notifications = [];
    this.idSeq = 1;
  }

  _nextId(prefix) {
    this.idSeq += 1;
    return `${prefix}-${this.idSeq}`;
  }

  _requireAdmin(actorId) {
    const actor = this.users.get(actorId);
    if (!actor || !actor.isAdmin) {
      throw new Error('Unauthorized: Admin access required');
    }
  }

  _insertNotification({ userId, category, title, message, type, broadcastId = null, threadId = null, linkUrl = null, linkPlatform = null, idempotencyKey = null }) {
    if (idempotencyKey) {
      const dup = this.notifications.find(
        (n) => n.userId === userId && n.idempotencyKey === idempotencyKey
      );
      if (dup) return false;
    }
    this.notifications.push({
      id: this._nextId('notif'),
      userId,
      category,
      title,
      message,
      type,
      broadcastId,
      threadId,
      linkUrl,
      linkPlatform,
      idempotencyKey,
      isRead: false,
      createdAt: new Date().toISOString(),
    });
    return true;
  }

  adminSaveBroadcast(actorId, { id = null, messageType, title, body, linkUrl = null, linkPlatform = null, scheduledAt = null }) {
    this._requireAdmin(actorId);
    if (!title?.trim() || !body?.trim()) throw new Error('Title and body are required');
    if (messageType === 'normal' && linkUrl) {
      throw new Error('Normal announcements cannot include external links');
    }
    const checked = validateBroadcastLink(linkUrl, linkPlatform || undefined);
    if (!checked.valid) {
      throw new Error(checked.error || 'Invalid broadcast link');
    }
    const broadcastId = id || this._nextId('bc');
    const rec = {
      id: broadcastId,
      messageType,
      title: title.trim(),
      body: body.trim(),
      linkUrl: checked.cleanUrl,
      linkPlatform: checked.platform,
      status: scheduledAt ? 'scheduled' : 'draft',
      scheduledAt,
      sentAt: null,
    };
    this.broadcasts.set(broadcastId, rec);
    return rec;
  }

  adminSendBroadcast(actorId, broadcastId) {
    this._requireAdmin(actorId);
    const bc = this.broadcasts.get(broadcastId);
    if (!bc) throw new Error('Broadcast not found');
    return this._deliverBroadcast(bc);
  }

  processScheduledTick(nowIso) {
    const nowMs = Date.parse(nowIso);
    let dispatched = 0;
    for (const bc of this.broadcasts.values()) {
      if (bc.status === 'scheduled' && bc.scheduledAt && Date.parse(bc.scheduledAt) <= nowMs) {
        this._deliverBroadcast(bc);
        dispatched += 1;
      }
    }
    return dispatched;
  }

  _deliverBroadcast(bc) {
    if (bc.status === 'sent') return 0;
    let delivered = 0;
    for (const user of this.users.values()) {
      if (user.isAdmin) continue;
      let threadId = null;
      if (bc.messageType === 'special') {
        const existingThread = [...this.threads.values()].find(
          (t) => t.broadcastId === bc.id && t.userId === user.id
        );
        if (!existingThread) {
          threadId = this._nextId('thr');
          this.threads.set(threadId, {
            id: threadId,
            broadcastId: bc.id,
            userId: user.id,
            status: 'open',
            userUnreadCount: 1,
            adminUnreadCount: 0,
          });
          this.messages.push({
            id: this._nextId('msg'),
            threadId,
            recipientUserId: user.id,
            senderRole: 'admin',
            body: bc.body,
          });
        } else {
          threadId = existingThread.id;
        }
      }

      const inserted = this._insertNotification({
        userId: user.id,
        category: bc.messageType === 'special' ? 'special_broadcast' : 'normal_broadcast',
        title: bc.title,
        message: bc.body,
        type: bc.messageType === 'special' ? 'special' : 'broadcast',
        broadcastId: bc.id,
        threadId,
        linkUrl: bc.linkUrl,
        linkPlatform: bc.linkPlatform,
        idempotencyKey: `bc_deliver:${bc.id}:${user.id}`,
      });
      if (inserted) delivered += 1;
    }
    bc.status = 'sent';
    bc.sentAt = new Date().toISOString();
    return delivered;
  }

  getUserNotifications(actorId) {
    return this.notifications.filter((n) => n.userId === actorId);
  }

  markRead(actorId, notifId) {
    const n = this.notifications.find((row) => row.id === notifId && row.userId === actorId);
    if (!n) throw new Error('Notification not found or unauthorized');
    n.isRead = true;
  }

  getThreadDetail(actorId, threadId) {
    const thr = this.threads.get(threadId);
    if (!thr || thr.userId !== actorId) {
      throw new Error('Unauthorized thread access');
    }
    thr.userUnreadCount = 0;
    return {
      thread: thr,
      messages: this.messages.filter((m) => m.threadId === threadId),
    };
  }

  replyToSpecial(actorId, threadId, body) {
    const thr = this.threads.get(threadId);
    if (!thr || thr.userId !== actorId) {
      throw new Error('Unauthorized: thread belongs to another user');
    }
    const bc = this.broadcasts.get(thr.broadcastId);
    if (!bc || bc.messageType !== 'special') {
      throw new Error('Replies are only permitted on Special Messages');
    }
    const clean = body?.trim();
    if (!clean) throw new Error('Reply cannot be empty');
    this.messages.push({
      id: this._nextId('msg'),
      threadId,
      recipientUserId: actorId,
      senderRole: 'user',
      body: clean,
    });
    thr.adminUnreadCount += 1;
  }

  adminReplyThread(actorId, threadId, body) {
    this._requireAdmin(actorId);
    const thr = this.threads.get(threadId);
    if (!thr) throw new Error('Thread not found');
    const clean = body?.trim();
    if (!clean) throw new Error('Reply cannot be empty');
    this.messages.push({
      id: this._nextId('msg'),
      threadId,
      recipientUserId: thr.userId,
      senderRole: 'admin',
      body: clean,
    });
    thr.adminUnreadCount = 0;
    thr.userUnreadCount += 1;
    const bc = this.broadcasts.get(thr.broadcastId);
    this._insertNotification({
      userId: thr.userId,
      category: 'special_broadcast',
      title: `Reply: ${bc?.title || 'Special Message'}`,
      message: clean,
      type: 'special',
      broadcastId: thr.broadcastId,
      threadId,
    });
  }

  getMetrics(actorId, broadcastId) {
    this._requireAdmin(actorId);
    const delivered = this.notifications.filter((n) => n.broadcastId === broadcastId).length;
    const read = this.notifications.filter((n) => n.broadcastId === broadcastId && n.isRead).length;
    const threads = [...this.threads.values()].filter((t) => t.broadcastId === broadcastId);
    const replies = this.messages.filter(
      (m) => m.senderRole === 'user' && threads.some((t) => t.id === m.threadId)
    ).length;
    return { delivered, read, threadCount: threads.length, replies };
  }

  onDepositStatus(userId, depositId, status) {
    if (status === 'waiting' || status === 'confirming' || status === 'sending') return false;
    if (status === 'finished' || status === 'confirmed') {
      return this._insertNotification({
        userId,
        category: 'deposit',
        title: 'Deposit Confirmed',
        message: 'Your deposit was credited to your wallet.',
        type: 'deposit',
        idempotencyKey: `dep_ok:${depositId}:${userId}`,
      });
    }
    if (['failed', 'expired', 'refunded', 'partially_paid'].includes(status)) {
      return this._insertNotification({
        userId,
        category: 'deposit',
        title: `Deposit ${status}`,
        message: `Deposit status is ${status}.`,
        type: 'deposit',
        idempotencyKey: `dep_fail:${depositId}:${status}:${userId}`,
      });
    }
    return false;
  }

  onWithdrawalStatus(userId, withdrawalId, status) {
    if (status === 'pending' || status === 'processing') return false;
    if (['completed', 'approved', 'paid'].includes(status)) {
      return this._insertNotification({
        userId,
        category: 'withdrawal',
        title: 'Withdrawal Completed',
        message: 'Your withdrawal request was processed.',
        type: 'withdrawal',
        idempotencyKey: `wd_ok:${withdrawalId}:${userId}`,
      });
    }
    if (['rejected', 'failed', 'flagged'].includes(status)) {
      return this._insertNotification({
        userId,
        category: 'withdrawal',
        title: `Withdrawal ${status}`,
        message: `Withdrawal request was ${status}.`,
        type: 'withdrawal',
        idempotencyKey: `wd_fail:${withdrawalId}:${status}:${userId}`,
      });
    }
    return false;
  }

  onLotteryLifecycle(eventId, status, hasWinningCodes = false) {
    let count = 0;
    for (const user of this.users.values()) {
      if (user.isAdmin) continue;
      if (status === 'active') {
        if (this._insertNotification({
          userId: user.id,
          category: 'lottery',
          title: 'New Lottery Round Open',
          message: 'A new 4-digit draw is now accepting entries.',
          type: 'lottery',
          idempotencyKey: `evt_avail:${eventId}:${user.id}`,
        })) count += 1;
      } else if (status === 'result_pending' || status === 'locked') {
        if (this._insertNotification({
          userId: user.id,
          category: 'lottery',
          title: 'Draw Closed — Result Upcoming',
          message: 'Ticket sales have closed. Results will publish soon.',
          type: 'lottery',
          idempotencyKey: `evt_upcoming:${eventId}:${user.id}`,
        })) count += 1;
      } else if ((status === 'completed' || status === 'settled') && hasWinningCodes) {
        if (this._insertNotification({
          userId: user.id,
          category: 'lottery',
          title: 'Official Lottery Result Published',
          message: 'Winning numbers have been published.',
          type: 'lottery',
          idempotencyKey: `evt_result:${eventId}:${user.id}`,
        })) count += 1;
      }
    }
    return count;
  }
}

// ---------------------------------------------------------------------------
// TEST 1 & 2: Normal Broadcast Creation, Delivery & Metrics + No Reply UI
// ---------------------------------------------------------------------------
test('T1/T2: Normal Broadcast creation, delivery, read metrics, and one-way no-reply rule', () => {
  const sim = new NotificationSystemSimulator();
  const bc = sim.adminSaveBroadcast('admin-1', {
    messageType: 'normal',
    title: 'Scheduled Maintenance Notice',
    body: 'Wallet sync maintenance completes in 10 minutes.',
  });
  const delivered = sim.adminSendBroadcast('admin-1', bc.id);
  assert.equal(delivered, 2);

  const aliceInbox = sim.getUserNotifications('user-a');
  assert.equal(aliceInbox.length, 1);
  assert.equal(aliceInbox[0].category, 'normal_broadcast');
  assert.equal(aliceInbox[0].threadId, null);

  sim.markRead('user-a', aliceInbox[0].id);
  const metrics = sim.getMetrics('admin-1', bc.id);
  assert.deepEqual(metrics, { delivered: 2, read: 1, threadCount: 0, replies: 0 });

  // UI verifies Normal announcements detail pane shows read-only notice & has no reply form inside it
  const normalStart = notificationsModalTsx.indexOf('data-testid="normal-broadcast-detail"');
  const specialStart = notificationsModalTsx.indexOf('data-testid="special-broadcast-conversation"');
  assert.ok(normalStart > 0 && specialStart > normalStart);
  const normalDetailSlice = notificationsModalTsx.slice(normalStart, specialStart);
  assert.match(normalDetailSlice, /One-way announcement/);
  assert.ok(!normalDetailSlice.includes('replyBody') && !normalDetailSlice.includes('<textarea'));
});

// ---------------------------------------------------------------------------
// TEST 3: Special Broadcast with Optional Social Link & Private Thread Creation
// ---------------------------------------------------------------------------
test('T3: Special Broadcast creates per-user private threads & renders safe non-embedded link badge', () => {
  const sim = new NotificationSystemSimulator();
  const bc = sim.adminSaveBroadcast('admin-1', {
    messageType: 'special',
    title: 'Grand Jackpot Livestream & VIP Bonus',
    body: 'Watch the official draw stream and message us here with your feedback.',
    linkPlatform: 'youtube',
    linkUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
  });
  const delivered = sim.adminSendBroadcast('admin-1', bc.id);
  assert.equal(delivered, 2);

  const aliceNotif = sim.getUserNotifications('user-a')[0];
  const bobNotif = sim.getUserNotifications('user-b')[0];
  assert.equal(aliceNotif.category, 'special_broadcast');
  assert.ok(aliceNotif.threadId && bobNotif.threadId);
  assert.notEqual(aliceNotif.threadId, bobNotif.threadId);
  assert.equal(aliceNotif.linkPlatform, 'youtube');
  assert.equal(aliceNotif.linkUrl, 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');

  // Verify safe outbound link attributes & zero video/iframe embedding in Notification Center
  assert.match(notificationsModalTsx, /target="_blank"\s+rel="noopener noreferrer"/);
  assert.doesNotMatch(notificationsModalTsx, /<iframe\b|<video\b|<embed\b/i);
  assert.doesNotMatch(adminBroadcastTsx, /<iframe\b|<video\b|<embed\b/i);
});

// ---------------------------------------------------------------------------
// TEST 4: Non-Admin Authorization Rejection (SQL + UI + Simulator)
// ---------------------------------------------------------------------------
test('T4: Non-admin attempt to invoke admin broadcast RPCs or console is strictly blocked', () => {
  const sim = new NotificationSystemSimulator();
  assert.throws(
    () => sim.adminSaveBroadcast('user-a', { messageType: 'normal', title: 'Spoof', body: 'Blocked' }),
    /Unauthorized: Admin access required/
  );

  // Verify PostgreSQL RPCs all gate on public.is_admin()
  const adminRpcNames = [
    'admin_save_broadcast',
    'admin_send_broadcast',
    'admin_get_broadcasts',
    'admin_get_broadcast_threads',
    'admin_get_thread_messages',
    'admin_reply_broadcast_thread',
    'admin_delete_broadcast',
  ];
  for (const fnName of adminRpcNames) {
    const fnRegex = new RegExp(`CREATE OR REPLACE FUNCTION public\\.${fnName}[\\s\\S]*?IF NOT public\\.is_admin\\(\\) THEN`, 'm');
    assert.match(migrationSql, fnRegex, `Missing public.is_admin() check in ${fnName}`);
  }

  // Verify RLS policies on admin_broadcasts and admin Console mounting gate
  assert.match(migrationSql, /CREATE POLICY "admin_broadcasts_admin_only"[\s\S]*?public\.is_admin\(\)/);
  assert.match(adminConsoleTsx, /activeAdminTab === 'notifications-broadcast' && \([\s\S]{0,120}<NotificationBroadcastCenter/);

  // Security blocker check: internal delivery engine revoked from authenticated + no custom GUC bypass
  assert.match(migrationSql, /REVOKE ALL ON FUNCTION public\._deliver_admin_broadcast\(uuid, integer\) FROM PUBLIC, anon, authenticated;/);
  assert.match(migrationSql, /GRANT EXECUTE ON FUNCTION public\._deliver_admin_broadcast\(uuid, integer\) TO service_role;/);
  assert.doesNotMatch(migrationSql, /earnflow\.internal_broadcasting/);
});

// ---------------------------------------------------------------------------
// TEST 5: Broadcast Link Allowlist (YouTube, Instagram, Facebook HTTPS only)
// ---------------------------------------------------------------------------
test('T5: Link validator accepts valid YouTube/Instagram/Facebook HTTPS URLs and rejects all disallowed inputs', () => {
  const validCases = [
    ['https://www.youtube.com/watch?v=abc123', 'youtube', 'youtube'],
    ['https://youtu.be/abc123', 'youtube', 'youtube'],
    ['https://m.youtube.com/live/xyz', null, 'youtube'],
    ['https://www.instagram.com/p/C9xyz123/', 'instagram', 'instagram'],
    ['https://instagram.com/earnflow.official', null, 'instagram'],
    ['https://www.facebook.com/earnflow/posts/123', 'facebook', 'facebook'],
    ['https://fb.watch/abcd1234/', null, 'facebook'],
    ['', null, null],
  ];

  for (const [url, platform, expected] of validCases) {
    const res = validateBroadcastLink(url, platform);
    assert.equal(res.valid, true, `Expected valid link for ${url}: ${res.error}`);
    assert.equal(res.platform, expected);
  }

  const invalidCases = [
    ['http://www.youtube.com/watch?v=abc', null],
    ['javascript:alert(1)', null],
    ['data:text/html,<script>alert(1)</script>', null],
    ['https://evil.com/phish', null],
    ['https://youtube.com.evil.com/watch?v=1', null],
    ['https://sub.youtu.be/abc', null],
    ['https://youtube.com:8443/watch?v=1', null],
    ['https://user:pass@www.youtube.com/watch?v=1', null],
    ['https://www.youtube.com/watch?v=1\nspoof', null],
    ['https://www.facebook.com/page', 'youtube'],
    ['https://www.instagram.com/reel/1', 'facebook'],
  ];

  for (const [url, platform] of invalidCases) {
    const res = validateBroadcastLink(url, platform);
    assert.equal(res.valid, false, `Expected rejected link for ${url}`);
  }

  assert.equal(detectPlatformFromHost('youtu.be'), 'youtube');
  assert.equal(getSupportedPlatformLabel('instagram'), 'Instagram');

  // SQL _validate_broadcast_link mirrors HTTPS + exact host allowlist + userinfo/port rejection
  assert.match(migrationSql, /CREATE OR REPLACE FUNCTION public\._validate_broadcast_link/);
  assert.match(migrationSql, /IF lower\(left\(v_url, 8\)\) <> 'https:\/\/' THEN/);
  assert.match(migrationSql, /'youtube\.com', 'www\.youtube\.com', 'm\.youtube\.com', 'youtu\.be'/);
  assert.match(migrationSql, /'instagram\.com', 'www\.instagram\.com', 'm\.instagram\.com'/);
  assert.match(migrationSql, /'facebook\.com', 'www\.facebook\.com', 'm\.facebook\.com', 'fb\.com', 'www\.fb\.com', 'fb\.watch'/);
  assert.match(migrationSql, /position\('@' IN v_authority\) > 0 OR position\(':' IN v_authority\) > 0/);
});

// ---------------------------------------------------------------------------
// TEST 6: Special Reply Permitted vs Normal Reply Strictly Denied
// ---------------------------------------------------------------------------
test('T6: Reply permitted for Special broadcasts only; Normal broadcast replies rejected', () => {
  const sim = new NotificationSystemSimulator();
  const special = sim.adminSaveBroadcast('admin-1', {
    messageType: 'special',
    title: 'VIP Feedback Channel',
    body: 'Reply privately here.',
  });
  sim.adminSendBroadcast('admin-1', special.id);
  const aliceThreadId = sim.getUserNotifications('user-a')[0].threadId;

  sim.replyToSpecial('user-a', aliceThreadId, 'Thank you! Loved the fast payouts.');
  const detail = sim.getThreadDetail('user-a', aliceThreadId);
  assert.equal(detail.messages.length, 2);
  assert.equal(detail.messages[1].senderRole, 'user');

  // Force a simulated bogus thread pointing to a normal broadcast -> reply must throw
  const normal = sim.adminSaveBroadcast('admin-1', {
    messageType: 'normal',
    title: 'Normal Only',
    body: 'No replies allowed.',
  });
  sim.threads.set('fake-thr', { id: 'fake-thr', broadcastId: normal.id, userId: 'user-a' });
  assert.throws(
    () => sim.replyToSpecial('user-a', 'fake-thr', 'Trying to reply'),
    /Replies are only permitted on Special Messages/
  );

  // SQL checks message_type <> 'special' inside reply_to_special_broadcast + rate limit
  assert.match(
    migrationSql,
    /CREATE OR REPLACE FUNCTION public\.reply_to_special_broadcast[\s\S]*?message_type <> 'special'[\s\S]*?_check_rate_limit\('bcast_reply_'/
  );
});

// ---------------------------------------------------------------------------
// TEST 7: Cross-User Privacy Isolation & Strict auth.uid() Ownership
// ---------------------------------------------------------------------------
test('T7: Private Special threads and inbox items cannot be read, modified, or replied to by another user', () => {
  const sim = new NotificationSystemSimulator();
  const special = sim.adminSaveBroadcast('admin-1', {
    messageType: 'special',
    title: 'Private Support Invite',
    body: 'Share your account question below.',
  });
  sim.adminSendBroadcast('admin-1', special.id);

  const aliceNotif = sim.getUserNotifications('user-a')[0];
  const bobNotif = sim.getUserNotifications('user-b')[0];

  assert.throws(() => sim.getThreadDetail('user-b', aliceNotif.threadId), /Unauthorized thread access/);
  assert.throws(() => sim.replyToSpecial('user-b', aliceNotif.threadId, 'Hijack'), /Unauthorized/);
  assert.throws(() => sim.markRead('user-b', aliceNotif.id), /unauthorized/i);
  assert.notEqual(aliceNotif.threadId, bobNotif.threadId);

  // Verify SQL FORCE RLS + auth.uid() scoping across all user tables & RPCs
  assert.match(migrationSql, /ALTER TABLE public\.broadcast_threads ENABLE ROW LEVEL SECURITY/);
  assert.match(migrationSql, /ALTER TABLE public\.broadcast_threads FORCE ROW LEVEL SECURITY/);
  assert.match(migrationSql, /ALTER TABLE public\.broadcast_messages ENABLE ROW LEVEL SECURITY/);
  assert.match(migrationSql, /ALTER TABLE public\.broadcast_messages FORCE ROW LEVEL SECURITY/);
  assert.match(migrationSql, /CREATE POLICY "broadcast_threads_select_own_or_admin"[\s\S]*?auth\.uid\(\)/);
  assert.match(migrationSql, /CREATE POLICY "broadcast_messages_select_own_or_admin"[\s\S]*?recipient_user_id/);
  assert.match(migrationSql, /CREATE (?:OR REPLACE )?FUNCTION public\.get_user_notifications[\s\S]*?auth\.uid\(\)/);
  assert.match(migrationSql, /CREATE (?:OR REPLACE )?FUNCTION public\.mark_notification_read[\s\S]*?auth\.uid\(\)/);
  assert.match(migrationSql, /CREATE (?:OR REPLACE )?FUNCTION public\.mark_all_notifications_read[\s\S]*?auth\.uid\(\)/);
  assert.match(migrationSql, /CREATE (?:OR REPLACE )?FUNCTION public\.clear_user_notifications[\s\S]*?auth\.uid\(\)/);
  assert.match(migrationSql, /CREATE TRIGGER trg_protect_user_notification_immutable_cols/);
});

// ---------------------------------------------------------------------------
// TEST 8: Admin Viewing & Replying Strictly to Single User Conversation
// ---------------------------------------------------------------------------
test('T8: Admin replies strictly to target private thread without leaking to other users', () => {
  const sim = new NotificationSystemSimulator();
  const special = sim.adminSaveBroadcast('admin-1', {
    messageType: 'special',
    title: 'Winner Concierge',
    body: 'Reply here for VIP concierge assistance.',
  });
  sim.adminSendBroadcast('admin-1', special.id);

  const aliceThreadId = sim.getUserNotifications('user-a')[0].threadId;
  sim.replyToSpecial('user-a', aliceThreadId, 'Need receipt check.');
  sim.adminReplyThread('admin-1', aliceThreadId, 'Verified! Your receipt is ready.');

  const aliceMessages = sim.getThreadDetail('user-a', aliceThreadId).messages;
  const bobThreadId = sim.getUserNotifications('user-b')[0].threadId;
  const bobMessages = sim.getThreadDetail('user-b', bobThreadId).messages;

  assert.equal(aliceMessages.length, 3);
  assert.equal(bobMessages.length, 1);
  assert.equal(sim.getUserNotifications('user-a').length, 2);
  assert.equal(sim.getUserNotifications('user-b').length, 1);
});

// ---------------------------------------------------------------------------
// TEST 9, 10, 11: Automatic Lottery Lifecycle Notifications (Zero Secrets)
// ---------------------------------------------------------------------------
test('T9/T10/T11: Lottery Created/Available, Draw Closed Upcoming Result, and Result Published triggers + no secret leakage', () => {
  const sim = new NotificationSystemSimulator();
  assert.equal(sim.onLotteryLifecycle('evt-99', 'active', false), 2);
  assert.equal(sim.onLotteryLifecycle('evt-99', 'result_pending', false), 2);
  assert.equal(sim.onLotteryLifecycle('evt-99', 'completed', true), 2);

  const aliceCategories = sim.getUserNotifications('user-a').map((n) => n.idempotencyKey);
  assert.deepEqual(aliceCategories, [
    'evt_avail:evt-99:user-a',
    'evt_upcoming:evt-99:user-a',
    'evt_result:evt-99:user-a',
  ]);

  // Verify SQL trigger handles all 3 lifecycle milestones & excludes secrets/salt/commitments
  // and resolves VIP eligibility directly without session-gated _is_user_vip()
  assert.match(migrationSql, /CREATE OR REPLACE FUNCTION public\.trg_fn_notify_lottery_event_lifecycle\(\)/);
  assert.match(migrationSql, /evt_avail:/);
  assert.match(migrationSql, /evt_upcoming:/);
  assert.match(migrationSql, /evt_result:/);
  assert.match(migrationSql, /COALESCE\(p\.player_type, 'normal'\) = 'vip'/);
  assert.doesNotMatch(migrationSql, /public\._is_user_vip\(/);
  assert.doesNotMatch(migrationSql, /winning_secret|server_salt|commit_hash/i);
});

// ---------------------------------------------------------------------------
// TEST 12 & 13: Deposit & Withdrawal Authoritative Status Notifications
// ---------------------------------------------------------------------------
test('T12/T13: Deposit & Withdrawal notify only at authoritative outcomes, never on initial waiting/pending states', () => {
  const sim = new NotificationSystemSimulator();

  // Initial / intermediate non-final deposit states emit nothing
  assert.equal(sim.onDepositStatus('user-a', 'dep-1', 'waiting'), false);
  assert.equal(sim.onDepositStatus('user-a', 'dep-1', 'confirming'), false);
  assert.equal(sim.onDepositStatus('user-a', 'dep-1', 'finished'), true);
  assert.equal(sim.onDepositStatus('user-a', 'dep-2', 'expired'), true);

  // Initial pending withdrawal emits nothing; completed/rejected emit once
  assert.equal(sim.onWithdrawalStatus('user-a', 'wd-1', 'pending'), false);
  assert.equal(sim.onWithdrawalStatus('user-a', 'wd-1', 'completed'), true);
  assert.equal(sim.onWithdrawalStatus('user-a', 'wd-2', 'flagged'), true);

  const notifs = sim.getUserNotifications('user-a');
  assert.equal(notifs.length, 4);

  // Verify SQL triggers exist on lottery_deposits and lottery_withdrawals
  assert.match(migrationSql, /CREATE TRIGGER trg_notify_deposit_outcome[\s\S]*?ON public\.lottery_deposits/);
  assert.match(migrationSql, /CREATE TRIGGER trg_notify_withdrawal_outcome[\s\S]*?ON public\.lottery_withdrawals/);
  assert.match(migrationSql, /IF v_new_status IN \('finished', 'confirmed'\)/);
  assert.match(migrationSql, /ELSIF v_new_status IN \('failed', 'expired', 'refunded', 'partially_paid'\)/);
  assert.match(migrationSql, /IF v_new_status = 'completed'/);
  assert.match(migrationSql, /ELSIF v_new_status IN \('flagged', 'rejected', 'failed'\)/);
});

// ---------------------------------------------------------------------------
// TEST 14: Duplicate Notification Prevention / Idempotency
// ---------------------------------------------------------------------------
test('T14: Repeated updates or retries never generate duplicate automatic or broadcast notifications', () => {
  const sim = new NotificationSystemSimulator();
  assert.equal(sim.onDepositStatus('user-a', 'dep-77', 'finished'), true);
  assert.equal(sim.onDepositStatus('user-a', 'dep-77', 'finished'), false);
  assert.equal(sim.onLotteryLifecycle('evt-10', 'active', false), 2);
  assert.equal(sim.onLotteryLifecycle('evt-10', 'active', false), 0);

  assert.equal(sim.getUserNotifications('user-a').length, 2);

  assert.match(migrationSql, /CREATE UNIQUE INDEX IF NOT EXISTS uq_user_notifications_user_idempotency/);
  assert.match(migrationSql, /ON CONFLICT \(user_id, idempotency_key\) WHERE user_id IS NOT NULL AND idempotency_key IS NOT NULL DO NOTHING/);
  assert.match(migrationSql, /IF v_bcast\.status IN \('sent', 'sending'\) THEN/);
});

// ---------------------------------------------------------------------------
// TEST 15: UI Integration, Mark/Clear, Bell Dropdown & No Back-Nav Regressions
// ---------------------------------------------------------------------------
test('T15: UI components support dropdown, /notifications route, read/clear actions, and preserve no-back-nav rules', () => {
  assert.match(navbarTsx, /navbar-notifications-bell/);
  assert.match(navbarTsx, /navbar-notifications-dropdown/);
  assert.match(navbarTsx, /Mark all read/i);
  assert.match(navbarTsx, /Open Notification Center/);

  assert.match(appTsx, /isNotificationsRoute/);
  assert.match(appTsx, /\/notifications/);
  assert.match(appTsx, /initialNotificationThreadId/);

  assert.match(notificationsModalTsx, /markNotificationAsRead/);
  assert.match(notificationsModalTsx, /markAllNotificationsAsRead/);
  assert.match(notificationsModalTsx, /clearUserNotifications/);
  assert.ok(!notificationsModalTsx.includes('Back to Platform'), 'NotificationsModal must not contain Back to Platform');
  assert.ok(!notificationsModalTsx.includes('ArrowLeft'), 'NotificationsModal must not import ArrowLeft');

  assert.match(lotteryContextTsx, /table: 'broadcast_threads'/);
  assert.match(lotteryContextTsx, /table: 'broadcast_messages'/);
});

// ---------------------------------------------------------------------------
// TEST 16: Scheduled Broadcast Dispatch Execution
// ---------------------------------------------------------------------------
test('T16: Scheduled broadcasts remain dormant before schedule time and deliver once upon trigger', () => {
  const sim = new NotificationSystemSimulator();
  const scheduled = sim.adminSaveBroadcast('admin-1', {
    messageType: 'normal',
    title: 'Weekend Bonus Drop',
    body: 'Claim double streak points today.',
    scheduledAt: '2026-12-03T12:00:00.000Z',
  });
  assert.equal(scheduled.status, 'scheduled');

  // Before scheduled timestamp -> 0 dispatched
  assert.equal(sim.processScheduledTick('2026-12-03T11:59:59.000Z'), 0);
  assert.equal(sim.getUserNotifications('user-a').length, 0);

  // At scheduled timestamp -> dispatched once
  assert.equal(sim.processScheduledTick('2026-12-03T12:00:00.000Z'), 1);
  assert.equal(sim.getUserNotifications('user-a').length, 1);

  // Subsequent ticks -> 0 dispatched (already sent)
  assert.equal(sim.processScheduledTick('2026-12-03T12:05:00.000Z'), 0);
  assert.equal(sim.getUserNotifications('user-a').length, 1);

  assert.match(migrationSql, /CREATE OR REPLACE FUNCTION public\.process_scheduled_broadcasts_tick\(\)/);
  assert.match(migrationSql, /FOR UPDATE SKIP LOCKED/);
  assert.match(migrationSql, /PERFORM public\.process_scheduled_broadcasts_tick\(\);[\s\S]*?EXCEPTION WHEN OTHERS THEN/);
});
