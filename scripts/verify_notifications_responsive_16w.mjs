/**
 * ============================================================================
 * 16-VIEWPORT RESPONSIVE & INTERACTIVE BROWSER VERIFICATION
 * ============================================================================
 * Runs headless Edge/Chrome against `vite preview` (`dist/`) with 100% local
 * CDP `Fetch.enable` interception + Supabase WebSocket stubbing. Zero real
 * network requests, zero Production connections, zero real broadcasts/emails.
 *
 * Viewports verified (all 16 required widths):
 *   320, 360, 375, 390, 414, 430, 480, 600,
 *   768, 820, 1024, 1280, 1366, 1440, 1600, 1920
 */

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';

const VIEWPORTS = [
  { width: 320, height: 640 },
  { width: 360, height: 740 },
  { width: 375, height: 812 },
  { width: 390, height: 844 },
  { width: 414, height: 896 },
  { width: 430, height: 932 },
  { width: 480, height: 854 },
  { width: 600, height: 900 },
  { width: 768, height: 1024 },
  { width: 820, height: 1180 },
  { width: 1024, height: 768 },
  { width: 1280, height: 800 },
  { width: 1366, height: 768 },
  { width: 1440, height: 900 },
  { width: 1600, height: 900 },
  { width: 1920, height: 1080 },
];

const DEMO_USER_ID = '11111111-1111-4111-8111-111111111111';
const DEMO_NORMAL_BCAST_ID = '22222222-2222-4222-8222-222222222221';
const DEMO_SPECIAL_BCAST_ID = '22222222-2222-4222-8222-222222222222';
const DEMO_THREAD_ID = '33333333-3333-4333-8333-333333333333';

const MOCK_NOTIFICATIONS = [
  {
    id: 'notif-special-1',
    user_id: DEMO_USER_ID,
    title: 'VIP Livestream Special Announcement',
    message: 'Join our verified community livestream and reply here privately.',
    type: 'special',
    category: 'special_broadcast',
    broadcast_id: DEMO_SPECIAL_BCAST_ID,
    thread_id: DEMO_THREAD_ID,
    thread_unread_count: 1,
    link_platform: 'youtube',
    link_url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    is_read: false,
    created_at: new Date().toISOString(),
  },
  {
    id: 'notif-normal-1',
    user_id: DEMO_USER_ID,
    title: 'Scheduled Maintenance Completed',
    message: 'All draw engines and TRC-20 deposit monitors are online.',
    type: 'broadcast',
    category: 'normal_broadcast',
    broadcast_id: DEMO_NORMAL_BCAST_ID,
    thread_id: null,
    is_read: false,
    created_at: new Date(Date.now() - 120000).toISOString(),
  },
  {
    id: 'notif-dep-1',
    user_id: DEMO_USER_ID,
    title: 'Deposit Confirmed (50.00 USDT)',
    message: 'Your 50.00 USDT (TRC-20) deposit has been confirmed and credited.',
    type: 'reward',
    category: 'deposit',
    action_url: 'wallet:deposits:dep-1',
    reference_id: 'dep-1',
    is_read: true,
    created_at: new Date(Date.now() - 300000).toISOString(),
  },
  {
    id: 'notif-wd-1',
    user_id: DEMO_USER_ID,
    title: 'Withdrawal Approved (25.00 USDT)',
    message: 'Your withdrawal request of 25.00 USDT has been processed.',
    type: 'reward',
    category: 'withdrawal',
    action_url: 'wallet:withdrawals:wd-1',
    reference_id: 'wd-1',
    is_read: true,
    created_at: new Date(Date.now() - 600000).toISOString(),
  },
  {
    id: 'notif-evt-1',
    user_id: DEMO_USER_ID,
    title: 'Official Result Published: Mega 4D #108',
    message: 'Draw results are live (Winning Digits: 4829). Open Results to verify.',
    type: 'lottery',
    category: 'lottery',
    action_url: 'results:evt-108',
    reference_id: 'evt-108',
    is_read: true,
    created_at: new Date(Date.now() - 900000).toISOString(),
  },
];

const MOCK_THREAD_DETAIL = {
  success: true,
  thread: {
    id: DEMO_THREAD_ID,
    broadcast_id: DEMO_SPECIAL_BCAST_ID,
    user_id: DEMO_USER_ID,
    status: 'open',
    user_unread_count: 0,
    admin_unread_count: 0,
  },
  broadcast: {
    id: DEMO_SPECIAL_BCAST_ID,
    title: 'VIP Livestream Special Announcement',
    message_type: 'special',
    link_platform: 'youtube',
    link_url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
  },
  messages: [
    {
      id: 'msg-1',
      thread_id: DEMO_THREAD_ID,
      sender_role: 'admin',
      body: 'Welcome! Watch our verified YouTube livestream link above and message us privately if you have questions.',
      created_at: new Date(Date.now() - 300000).toISOString(),
    },
    {
      id: 'msg-2',
      thread_id: DEMO_THREAD_ID,
      sender_role: 'user',
      body: 'Thanks! Everything loaded fast on mobile.',
      created_at: new Date(Date.now() - 120000).toISOString(),
    },
  ],
};

const MOCK_ADMIN_BROADCASTS = [
  {
    id: DEMO_SPECIAL_BCAST_ID,
    message_type: 'special',
    title: 'VIP Livestream Special Announcement',
    content: 'Join our verified community livestream and reply here privately.',
    link_platform: 'youtube',
    link_url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    status: 'sent',
    total_recipients: 120,
    delivered_count: 120,
    read_count: 84,
    reply_count: 19,
    thread_count: 120,
    unread_reply_threads: 3,
    sent_at: new Date(Date.now() - 3600000).toISOString(),
    created_at: new Date(Date.now() - 3600000).toISOString(),
  },
  {
    id: DEMO_NORMAL_BCAST_ID,
    message_type: 'normal',
    title: 'Scheduled Maintenance Completed',
    content: 'All draw engines and TRC-20 deposit monitors are online.',
    link_platform: null,
    link_url: null,
    status: 'sent',
    total_recipients: 120,
    delivered_count: 120,
    read_count: 95,
    reply_count: 0,
    thread_count: 0,
    unread_reply_threads: 0,
    sent_at: new Date(Date.now() - 7200000).toISOString(),
    created_at: new Date(Date.now() - 7200000).toISOString(),
  },
];

const MOCK_ADMIN_THREADS = [
  {
    id: DEMO_THREAD_ID,
    broadcast_id: DEMO_SPECIAL_BCAST_ID,
    user_id: DEMO_USER_ID,
    username: 'demo_player',
    email: 'demo_player@gmail.com',
    status: 'open',
    user_unread_count: 0,
    admin_unread_count: 1,
    last_message_at: new Date().toISOString(),
    last_message_preview: 'Thanks! Everything loaded fast on mobile.',
    last_sender_role: 'user',
    message_count: 2,
  },
];

class CDP {
  constructor(wsUrl) {
    this.ws = new WebSocket(wsUrl);
    this.id = 0;
    this.pending = new Map();
    this.listeners = new Map();
  }
  async connect() {
    await new Promise((resolve, reject) => {
      this.ws.addEventListener('open', resolve);
      this.ws.addEventListener('error', reject);
    });
    this.ws.addEventListener('message', (ev) => {
      const msg = JSON.parse(ev.data);
      if (msg.id && this.pending.has(msg.id)) {
        const { resolve, reject } = this.pending.get(msg.id);
        this.pending.delete(msg.id);
        if (msg.error) reject(new Error(`${msg.error.code}: ${msg.error.message}`));
        else resolve(msg.result);
      } else if (msg.method && this.listeners.has(msg.method)) {
        for (const fn of this.listeners.get(msg.method)) fn(msg.params);
      }
    });
  }
  send(method, params = {}) {
    const id = ++this.id;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }
  on(method, fn) {
    if (!this.listeners.has(method)) this.listeners.set(method, []);
    this.listeners.get(method).push(fn);
  }
  async eval(expression) {
    const res = await this.send('Runtime.evaluate', {
      expression,
      awaitPromise: true,
      returnByValue: true,
    });
    if (res.exceptionDetails) {
      throw new Error(`Eval error: ${JSON.stringify(res.exceptionDetails)}`);
    }
    return res.result?.value;
  }
  close() {
    this.ws.close();
  }
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function waitFor(fn, timeoutMs = 15000, label = 'condition') {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    const val = await fn();
    if (val) return val;
    await sleep(100);
  }
  throw new Error(`Timed out waiting for ${label}`);
}

function findBrowserExecutable() {
  const candidates = [
    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
    '/usr/bin/google-chrome',
    '/usr/bin/chromium',
    '/usr/bin/chromium-browser',
  ];
  return candidates.find((p) => fs.existsSync(p)) || null;
}

function buildMockResponse(url, method, reqHeaders = {}) {
  if (method === 'OPTIONS') {
    return {
      status: 204,
      headers: [
        { name: 'access-control-allow-origin', value: '*' },
        { name: 'access-control-allow-methods', value: 'GET, POST, PUT, PATCH, DELETE, OPTIONS' },
        { name: 'access-control-allow-headers', value: '*' },
      ],
      body: '',
    };
  }

  const acceptHeader = String(reqHeaders?.Accept || reqHeaders?.accept || '').toLowerCase();
  const expectsSingleObject = acceptHeader.includes('vnd.pgrst.object+json');

  let payload = [];
  if (url.includes('/auth/v1/user')) {
    payload = {
      id: DEMO_USER_ID,
      aud: 'authenticated',
      role: 'authenticated',
      email: 'demo_admin@gmail.com',
      app_metadata: { provider: 'email', providers: ['email'] },
      user_metadata: { full_name: 'Demo Admin', username: 'demo_admin' },
    };
  } else if (url.includes('/auth/v1/token')) {
    payload = {
      access_token: 'mock-access-token',
      refresh_token: 'mock-refresh-token',
      expires_in: 3600,
      expires_at: Math.floor(Date.now() / 1000) + 3600,
      token_type: 'bearer',
      user: {
        id: DEMO_USER_ID,
        aud: 'authenticated',
        role: 'authenticated',
        email: 'demo_admin@gmail.com',
        user_metadata: { full_name: 'Demo Admin', username: 'demo_admin' },
      },
    };
  } else if (url.includes('/rest/v1/rpc/get_user_notifications')) {
    payload = {
      success: true,
      notifications: MOCK_NOTIFICATIONS,
      unread_count: MOCK_NOTIFICATIONS.filter((n) => !n.is_read).length,
    };
  } else if (url.includes('/rest/v1/rpc/get_broadcast_thread_detail')) {
    payload = MOCK_THREAD_DETAIL;
  } else if (url.includes('/rest/v1/rpc/admin_get_broadcasts')) {
    payload = { success: true, broadcasts: MOCK_ADMIN_BROADCASTS };
  } else if (url.includes('/rest/v1/rpc/admin_get_broadcast_threads')) {
    payload = { success: true, threads: MOCK_ADMIN_THREADS };
  } else if (url.includes('/rest/v1/rpc/admin_get_thread_messages')) {
    payload = { success: true, thread: MOCK_THREAD_DETAIL.thread, broadcast: MOCK_THREAD_DETAIL.broadcast, messages: MOCK_THREAD_DETAIL.messages };
  } else if (url.includes('/rest/v1/rpc/get_user_daily_bonus_status')) {
    payload = { success: true, streak_days: 3, claimed_today: false };
  } else if (url.includes('/rest/v1/rpc/')) {
    payload = { success: true };
  } else if (url.includes('/rest/v1/profiles')) {
    const profileObj = {
      id: DEMO_USER_ID,
      username: 'demo_admin',
      email: 'demo_admin@gmail.com',
      role: 'super_admin',
      is_admin: true,
      is_super_admin: true,
      vip_tier: 'vip',
      status: 'active',
    };
    payload = expectsSingleObject ? profileObj : [profileObj];
  } else if (url.includes('/rest/v1/lottery_wallets')) {
    const walletObj = { id: 'w-1', user_id: DEMO_USER_ID, address: 'T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb', balance: 250.0, locked_balance: 0 };
    payload = expectsSingleObject ? walletObj : [walletObj];
  } else if (expectsSingleObject) {
    payload = null;
  }

  return {
    status: 200,
    headers: [
      { name: 'content-type', value: 'application/json' },
      { name: 'access-control-allow-origin', value: '*' },
      { name: 'access-control-allow-headers', value: '*' },
    ],
    body: JSON.stringify(payload),
  };
}

async function runResponsiveVerification() {
  const browserExe = findBrowserExecutable();
  if (!browserExe) {
    throw new Error('Edge/Chrome executable not found on system');
  }
  if (!fs.existsSync(path.join(process.cwd(), 'dist', 'index.html'))) {
    throw new Error('dist/index.html missing — run npm run build first');
  }

  const previewPort = 4187;
  const debugPort = 9237;
  const profileDir = path.join(os.tmpdir(), `ef_notif_16w_${Date.now()}`);
  const previewCmd = process.platform === 'win32'
    ? spawn('cmd.exe', ['/c', `npx.cmd vite preview --host 127.0.0.1 --port ${previewPort} --strictPort`], { stdio: 'ignore', windowsHide: true })
    : spawn('npx', ['vite', 'preview', '--host', '127.0.0.1', '--port', String(previewPort), '--strictPort'], { stdio: 'ignore' });

  let browserProc = null;
  let cdp = null;
  const jsErrors = [];
  const failures = [];

  try {
    await waitFor(async () => {
      try {
        return (await fetch(`http://127.0.0.1:${previewPort}/`)).ok;
      } catch {
        return false;
      }
    }, 15000, 'vite preview server');

    browserProc = spawn(
      browserExe,
      [
        '--headless=new',
        '--disable-gpu',
        `--remote-debugging-port=${debugPort}`,
        `--user-data-dir=${profileDir}`,
        '--no-first-run',
        '--no-default-browser-check',
        'about:blank',
      ],
      { stdio: 'ignore', windowsHide: true }
    );

    const target = await waitFor(async () => {
      try {
        const list = await (await fetch(`http://127.0.0.1:${debugPort}/json/list`)).json();
        return list.find((t) => t.type === 'page');
      } catch {
        return null;
      }
    }, 15000, 'CDP page target');

    cdp = new CDP(target.webSocketDebuggerUrl);
    await cdp.connect();
    await cdp.send('Page.enable');
    await cdp.send('Runtime.enable');
    await cdp.send('Fetch.enable', {
      patterns: [{ urlPattern: '*supabase.co*', requestStage: 'Request' }],
    });

    cdp.on('Fetch.requestPaused', async (ev) => {
      try {
        const mock = buildMockResponse(ev.request.url, ev.request.method, ev.request.headers);
        await cdp.send('Fetch.fulfillRequest', {
          requestId: ev.requestId,
          responseCode: mock.status,
          responseHeaders: mock.headers,
          body: Buffer.from(mock.body, 'utf8').toString('base64'),
        });
      } catch {
        try {
          await cdp.send('Fetch.failRequest', { requestId: ev.requestId, errorReason: 'Failed' });
        } catch {}
      }
    });

    cdp.on('Runtime.exceptionThrown', (params) => {
      const desc = params?.exceptionDetails?.exception?.description || params?.exceptionDetails?.text || 'Unknown JS exception';
      jsErrors.push(desc);
    });

    const sessionJson = JSON.stringify({
      access_token: 'mock-access-token',
      refresh_token: 'mock-refresh-token',
      expires_in: 86400,
      expires_at: Math.floor(Date.now() / 1000) + 86400,
      token_type: 'bearer',
      user: {
        id: DEMO_USER_ID,
        aud: 'authenticated',
        role: 'authenticated',
        email: 'demo_admin@gmail.com',
        app_metadata: { provider: 'email', providers: ['email'] },
        user_metadata: { full_name: 'Demo Admin', username: 'demo_admin' },
      },
    });

    await cdp.send('Page.addScriptToEvaluateOnNewDocument', {
      source: `
        localStorage.setItem('sb-pkloymdzdjykpsutpyqk-auth-token', ${JSON.stringify(sessionJson)});
        if (!window.location.pathname.startsWith('/admin')) {
          sessionStorage.setItem('earnflow_view_mode_user', 'true');
        } else {
          sessionStorage.removeItem('earnflow_view_mode_user');
        }
        (function() {
          const OrigWS = window.WebSocket;
          window.WebSocket = function(url, protocols) {
            if (typeof url === 'string' && url.includes('supabase.co')) {
              return {
                readyState: 1,
                CONNECTING: 0, OPEN: 1, CLOSING: 2, CLOSED: 3,
                send() {},
                close() {},
                addEventListener() {},
                removeEventListener() {}
              };
            }
            return protocols ? new OrigWS(url, protocols) : new OrigWS(url);
          };
          window.WebSocket.CONNECTING = 0;
          window.WebSocket.OPEN = 1;
          window.WebSocket.CLOSING = 2;
          window.WebSocket.CLOSED = 3;
        })();
      `,
    });

    // -----------------------------------------------------------------------
    // PASS 1: User Header Bell, Dropdown, Full Notification Center, Special & Normal Detail
    // -----------------------------------------------------------------------
    await cdp.send('Page.navigate', { url: `http://127.0.0.1:${previewPort}/` });
    await waitFor(
      () => cdp.eval(`Boolean(document.querySelector('[data-testid="navbar-notifications-bell"]'))`),
      15000,
      'Navbar notification bell'
    );

    console.log('--- Checking User Bell, Dropdown & Notification Center across all 16 viewports ---');
    for (const vp of VIEWPORTS) {
      await cdp.send('Emulation.setDeviceMetricsOverride', {
        width: vp.width,
        height: vp.height,
        deviceScaleFactor: 1,
        mobile: vp.width < 768,
      });
      await sleep(90);

      const userCheck = await cdp.eval(`(() => {
        const vw = window.innerWidth;
        const bell = document.querySelector('[data-testid="navbar-notifications-bell"]');
        if (!bell) return { ok: false, reason: 'Bell missing' };
        const bellRect = bell.getBoundingClientRect();
        bell.click();
        return {
          ok: bellRect.right <= vw + 1 && bellRect.left >= -1,
          bellRight: Math.round(bellRect.right),
          vw
        };
      })()`);

      await waitFor(
        () => cdp.eval(`Boolean(document.querySelector('[data-testid="navbar-notifications-dropdown"]'))`),
        4000,
        `Dropdown open at ${vp.width}px`
      );

      const dropCheck = await cdp.eval(`(() => {
        const vw = window.innerWidth;
        const dd = document.querySelector('[data-testid="navbar-notifications-dropdown"]');
        const r = dd.getBoundingClientRect();
        const openBtn = document.querySelector('[data-testid="navbar-open-notification-center"]');
        const btnR = openBtn.getBoundingClientRect();
        const overflow = document.documentElement.scrollWidth > vw + 1;
        openBtn.click();
        return {
          ok: !overflow && r.left >= -1 && r.right <= vw + 1 && btnR.width > 60,
          overflow,
          left: Math.round(r.left),
          right: Math.round(r.right),
          vw
        };
      })()`);

      await waitFor(
        () => cdp.eval(`Boolean(document.querySelector('[data-testid="notifications-center-modal"]'))`),
        4000,
        `Notification Center modal at ${vp.width}px`
      );

      const modalCheck = await cdp.eval(`(() => {
        const vw = window.innerWidth;
        const modal = document.querySelector('[data-testid="notifications-center-modal"]');
        const r = modal.getBoundingClientRect();
        const overflow = modal.scrollWidth > vw + 1 || document.documentElement.scrollWidth > vw + 1;
        const closeBtn = modal.querySelector('button[aria-label="Close notifications"]');
        if (closeBtn) closeBtn.click();
        return {
          ok: !overflow && r.width <= vw + 1,
          overflow,
          modalScrollW: modal.scrollWidth,
          vw
        };
      })()`);

      await sleep(70);

      if (!userCheck.ok || !dropCheck.ok || !modalCheck.ok) {
        failures.push(`User UI failed at ${vp.width}px: ${JSON.stringify({ userCheck, dropCheck, modalCheck })}`);
        console.log(`❌ ${vp.width}px User UI failed`);
      } else {
        console.log(`✅ ${vp.width}px User Bell, Dropdown & Notification Center pass`);
      }
    }

    // Verify Special Thread reply UI + Safe YouTube link + Normal Broadcast No-Reply Detail at Mobile (320px) and Desktop (1440px)
    for (const vp of [{ width: 320, height: 640 }, { width: 768, height: 1024 }, { width: 1440, height: 900 }]) {
      await cdp.send('Emulation.setDeviceMetricsOverride', {
        width: vp.width,
        height: vp.height,
        deviceScaleFactor: 1,
        mobile: vp.width < 768,
      });
      await cdp.eval(`document.querySelector('[data-testid="navbar-notifications-bell"]').click()`);
      await waitFor(() => cdp.eval(`Boolean(document.querySelector('[data-testid="navbar-open-notification-center"]'))`), 3000);
      await cdp.eval(`document.querySelector('[data-testid="navbar-open-notification-center"]').click()`);
      await waitFor(() => cdp.eval(`Boolean(document.querySelector('[data-testid="notifications-center-modal"]'))`), 3000);

      // Open Special Broadcast card
      await cdp.eval(`(() => {
        const cards = [...document.querySelectorAll('[data-testid="notifications-center-modal"] h3')];
        const specialCard = cards.find(h => h.textContent.includes('VIP Livestream Special Announcement'));
        specialCard.closest('div.group').click();
      })()`);
      await waitFor(() => cdp.eval(`Boolean(document.querySelector('[data-testid="special-broadcast-conversation"]'))`), 4000);
      await sleep(80);

      const specialStats = await cdp.eval(`(() => {
        const vw = window.innerWidth;
        const pane = document.querySelector('[data-testid="special-broadcast-conversation"]');
        const link = pane.querySelector('a[href*="youtube.com"]');
        const textarea = pane.querySelector('textarea');
        return {
          ok: pane.scrollWidth <= vw + 1 && Boolean(link) && link.getAttribute('rel') === 'noopener noreferrer' && Boolean(textarea) && textarea.getBoundingClientRect().width > 120,
          scrollW: pane.scrollWidth,
          vw
        };
      })()`);

      if (!specialStats.ok) {
        failures.push(`Special thread UI check failed at ${vp.width}px: ${JSON.stringify(specialStats)}`);
      }

      // Back to All Notifications & open Normal Announcement
      await cdp.eval(`(() => {
        const backBtn = [...document.querySelectorAll('[data-testid="special-broadcast-conversation"] button')].find(b => b.textContent.includes('All Notifications'));
        backBtn.click();
      })()`);
      await sleep(80);
      await cdp.eval(`(() => {
        const cards = [...document.querySelectorAll('[data-testid="notifications-center-modal"] h3')];
        const normCard = cards.find(h => h.textContent.includes('Scheduled Maintenance Completed'));
        normCard.closest('div.group').click();
      })()`);
      await waitFor(() => cdp.eval(`Boolean(document.querySelector('[data-testid="normal-broadcast-detail"]'))`), 3000);
      const normalStats = await cdp.eval(`(() => {
        const pane = document.querySelector('[data-testid="normal-broadcast-detail"]');
        const hasTextarea = Boolean(pane.querySelector('textarea'));
        const closeBtn = document.querySelector('[data-testid="notifications-center-modal"] button[aria-label="Close notifications"]');
        if (closeBtn) closeBtn.click();
        return {
          ok: !hasTextarea && pane.textContent.includes('One-way announcement'),
        };
      })()`);
      if (!normalStats.ok) {
        failures.push(`Normal detail UI check failed at ${vp.width}px`);
      }
    }

    // -----------------------------------------------------------------------
    // PASS 2: Admin Console -> Notification & Broadcast Center across all 16 widths
    // -----------------------------------------------------------------------
    console.log('--- Checking Admin Notification & Broadcast Center across all 16 viewports ---');
    await cdp.send('Page.navigate', { url: `http://127.0.0.1:${previewPort}/admin/notifications` });
    await waitFor(
      () => cdp.eval(`document.body.innerText.includes('Notification & Broadcast Center')`),
      15000,
      'Admin Notification & Broadcast Center'
    );

    for (const vp of VIEWPORTS) {
      await cdp.send('Emulation.setDeviceMetricsOverride', {
        width: vp.width,
        height: vp.height,
        deviceScaleFactor: 1,
        mobile: vp.width < 768,
      });
      await sleep(90);

      const adminStats = await cdp.eval(`(() => {
        const vw = window.innerWidth;
        const overflow = document.documentElement.scrollWidth > vw + 1;
        const buttons = [...document.querySelectorAll('button')];
        const hasCompose = document.body.innerText.includes('Compose Message') || document.body.innerText.includes('Create New Message');
        return {
          ok: !overflow && hasCompose && buttons.length > 3,
          overflow,
          scrollW: document.documentElement.scrollWidth,
          vw
        };
      })()`);

      if (!adminStats.ok) {
        failures.push(`Admin UI overflow/render fail at ${vp.width}px: ${JSON.stringify(adminStats)}`);
        console.log(`❌ ${vp.width}px Admin UI failed (${adminStats.scrollW} > ${adminStats.vw})`);
      } else {
        console.log(`✅ ${vp.width}px Admin Notification & Broadcast Center passes`);
      }
    }

    if (jsErrors.length > 0) {
      failures.push(`Runtime JS errors detected: ${jsErrors.join(' | ')}`);
    }
  } finally {
    if (cdp) {
      try { cdp.close(); } catch {}
    }
    if (browserProc) {
      try { browserProc.kill(); } catch {}
    }
    try { previewCmd.kill(); } catch {}
    if (process.platform === 'win32') {
      spawn('taskkill', ['/F', '/T', '/PID', String(previewCmd.pid)], { stdio: 'ignore', windowsHide: true });
    }
    try {
      fs.rmSync(profileDir, { recursive: true, force: true });
    } catch {}
  }

  console.log('\n================================================');
  if (failures.length > 0) {
    console.error('❌ RESPONSIVE VERIFICATION FAILED:');
    for (const f of failures) console.error('  -', f);
    process.exit(1);
  } else {
    console.log('✅ ALL 16 VIEWPORTS VERIFIED WITH ZERO OVERFLOW AND ZERO JS ERRORS');
  }
}

runResponsiveVerification().catch((err) => {
  console.error('❌ Harness error:', err);
  process.exit(1);
});
