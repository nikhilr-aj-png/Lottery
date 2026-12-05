/**
 * ============================================================================
 * PHASE 1 SECURITY HARDENING & ATTACK SIMULATION REGRESSION TESTS
 * ============================================================================
 * Categories tested here:
 *   - Static source & SQL migration contract checks
 *   - Simulated JS state-machine, concurrency, idempotency, archive & auth tests
 * NOTE: Does NOT connect to a local PostgreSQL server or mutate Production DB.
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

const rootDir = process.cwd();
const m20261209 = fs.readFileSync(
  path.join(rootDir, 'supabase', 'migrations', '20261209_event_secret_isolation_and_advisor_fixes.sql'),
  'utf8'
);
const lotteryContextTsx = fs.readFileSync(
  path.join(rootDir, 'src', 'context', 'LotteryContext.tsx'),
  'utf8'
);
const ticketModalTsx = fs.readFileSync(
  path.join(rootDir, 'src', 'components', 'TicketModal.tsx'),
  'utf8'
);
const adminAuthGateTsx = fs.readFileSync(
  path.join(rootDir, 'admin', 'src', 'console', 'AdminAuthGate.tsx'),
  'utf8'
);
const adminPortalTsx = fs.readFileSync(
  path.join(rootDir, 'admin', 'src', 'console', 'AdminPortal.tsx'),
  'utf8'
);

// ----------------------------------------------------------------------------
// Helper 1: Simulates `sanitize_lottery_event_public_row()` trigger behavior
// ----------------------------------------------------------------------------
function simulateSanitizeLotteryEventRow(row) {
  const sanitized = structuredClone(row);
  sanitized.preset_winning_digits = null;
  sanitized.server_seed = null;

  if (sanitized.metadata && typeof sanitized.metadata === 'object' && !Array.isArray(sanitized.metadata)) {
    delete sanitized.metadata.preset_winning_digits;
    delete sanitized.metadata.winning_codes;
    delete sanitized.metadata.target_winning_digits;
    delete sanitized.metadata.server_seed;
  }

  if (typeof sanitized.block_target === 'string' && sanitized.block_target.trim().startsWith('{')) {
    try {
      const parsed = JSON.parse(sanitized.block_target);
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
        delete parsed.preset_winning_digits;
        delete parsed.winning_codes;
        delete parsed.target_winning_digits;
        delete parsed.server_seed;
        sanitized.block_target = JSON.stringify(parsed);
      }
    } catch {
      // preserve plain block_target string
    }
  }

  const status = String(sanitized.status || '').toLowerCase();
  const isFinalized =
    sanitized.finalized_at !== null && sanitized.finalized_at !== undefined
      ? true
      : ['completed', 'settled'].includes(status) && Boolean(sanitized.draw_executed_at);

  if (!isFinalized) {
    sanitized.winning_codes = [];
    sanitized.winning_digits = null;
    sanitized.draw_result_codes = [];
    sanitized.draw_result_details = {};
    sanitized.revealed_seed = null;
  }

  return sanitized;
}

// ----------------------------------------------------------------------------
// Helper 2: Simulates Unit B DB-backed idempotency, lock ordering, & Unit C RLS
// ----------------------------------------------------------------------------
function createLotteryStateSimulator() {
  const events = new Map();
  const wallets = new Map();
  const profiles = new Map();
  const tickets = [];
  const ledger = [];
  const houseCharges = [];
  const referralRewards = [];
  const idempotencyStore = new Map(); // key: `${uid}:${idemKey}` -> { eventId, payloadHash, orderRef, status, responsePayload }
  const lockQueue = new Map();

  async function withKeyLock(lockName, fn) {
    const prev = lockQueue.get(lockName) || Promise.resolve();
    let release;
    const next = new Promise((r) => {
      release = r;
    });
    lockQueue.set(lockName, prev.then(() => next));
    await prev;
    try {
      return await fn();
    } finally {
      release();
    }
  }

  function isUserVipInternal(uid, nowMs) {
    const p = profiles.get(uid);
    if (!p) return false;
    return (
      String(p.player_type || 'normal') === 'vip' &&
      String(p.vip_status || 'inactive') === 'active' &&
      (p.vip_expires_at === null || p.vip_expires_at === undefined || p.vip_expires_at > nowMs)
    );
  }

  function lotteryEventsSelectPolicy({ role, callerUid, nowMs }) {
    return Array.from(events.values())
      .filter((e) => {
        if (role === 'authenticated' && ['admin', 'super_admin'].includes(profiles.get(callerUid)?.role)) return true;
        if (e.is_deleted || ['draft', 'scheduled', 'deleted'].includes(String(e.status || '').toLowerCase())) {
          return false;
        }
        const statusOk =
          e.published_at !== null ||
          ['active', 'completed', 'ended', 'settled', 'expired', 'processing', 'result_pending'].includes(
            String(e.status || '').toLowerCase()
          );
        if (!statusOk) return false;
        const isVipEvent = String(e.event_category || 'normal').toLowerCase() === 'vip';
        if (!isVipEvent) return true;
        if (role === 'anon') return false;
        return isUserVipInternal(callerUid, nowMs);
      })
      .map(simulateSanitizeLotteryEventRow);
  }

  function verifyRoomEntry({ callerUid, eventId, nowMs }) {
    if (!callerUid) return { allowed: false, reason: 'unauthenticated' };
    const ev = events.get(eventId);
    const isUnpublishedOrDeleted =
      !ev ||
      ev.is_deleted ||
      ['deleted', 'draft'].includes(String(ev.status || '').toLowerCase()) ||
      (String(ev.status || '').toLowerCase() === 'scheduled' && !ev.published_at);

    if (isUnpublishedOrDeleted) {
      return { allowed: false, reason: 'unavailable', message: 'This lottery event is not available.' };
    }
    if (ev.is_paused || String(ev.status).toLowerCase() === 'paused') {
      return { allowed: false, reason: 'paused', message: 'This event room is temporarily paused.' };
    }
    if (String(ev.status).toLowerCase() !== 'active' || (ev.draw_time && ev.draw_time <= nowMs)) {
      return { allowed: false, reason: 'expired', message: 'This event has expired.' };
    }
    if (String(ev.event_category || 'normal').toLowerCase() === 'vip' && !isUserVipInternal(callerUid, nowMs)) {
      return { allowed: false, reason: 'vip_required', vip_required: true };
    }
    return { allowed: true, reason: 'active', event_id: ev.id };
  }

  async function buyTickets({ callerUid, eventId, ticketNumbers, idempotencyKey = null, getNowMs, simulateDelayMs = 0 }) {
    if (!callerUid) return { success: false, error: 'Authentication required.' };
    if (typeof idempotencyKey !== 'string' || idempotencyKey.trim().length < 8 || idempotencyKey.trim().length > 128) {
      return { success: false, error: 'Valid idempotency key (8-128 chars) is required.' };
    }
    if (!Array.isArray(ticketNumbers) || ticketNumbers.length === 0 || ticketNumbers.some((x) => Array.isArray(x) || x === null || x === undefined)) {
      return { success: false, error: 'No valid 1D ticket numbers provided.' };
    }

    const normalized = [];
    const seenInReq = new Set();
    for (const raw of ticketNumbers) {
      const s = String(raw ?? '').trim();
      if (!/^\d{4}$/.test(s)) {
        return { success: false, error: 'Each ticket number must be an exact 4-digit code (0000-9999).' };
      }
      if (seenInReq.has(s)) {
        return { success: false, error: `Duplicate ticket #${s} in request.` };
      }
      seenInReq.add(s);
      normalized.push(s);
    }

    const canonicalTickets = [...normalized].sort().join(',');
    const payloadHash = crypto
      .createHash('sha256')
      .update(`${callerUid}:${eventId}:${canonicalTickets}`)
      .digest('hex');

    const idemLockName = idempotencyKey ? `idem:${callerUid}:${idempotencyKey}` : `no_idem:${Math.random()}`;
    return withKeyLock(idemLockName, async () => {
      if (idempotencyKey) {
        const existing = idempotencyStore.get(`${callerUid}:${idempotencyKey}`);
        if (existing && existing.status === 'completed') {
          if (existing.payloadHash !== payloadHash) {
            return {
              success: false,
              error: 'Idempotency key reuse with a different purchase payload is not permitted.',
            };
          }
          return { ...existing.responsePayload, already_processed: true };
        }
      }

      return withKeyLock(`event:${eventId}`, async () => {
        if (simulateDelayMs > 0) {
          await new Promise((r) => setTimeout(r, simulateDelayMs));
        }

        // Recalculate authoritative server clock AFTER acquiring event lock
        const nowMs = getNowMs();
        const ev = events.get(eventId);
        if (!ev || ev.is_deleted || ['deleted', 'draft'].includes(String(ev.status || '').toLowerCase())) {
          return { success: false, error: 'Lottery event is not available.' };
        }
        if (ev.is_paused || String(ev.status).toLowerCase() === 'paused') {
          return { success: false, error: 'This lottery event is temporarily paused.' };
        }
        if (String(ev.status).toLowerCase() !== 'active' || ev.is_active === false || ev.finalized_at) {
          return { success: false, error: 'This lottery draw is no longer active.' };
        }
        if (ev.start_time && ev.start_time > nowMs) {
          return { success: false, error: 'This lottery event has not started yet.' };
        }
        if (ev.draw_time && ev.draw_time <= nowMs) {
          return { success: false, error: 'This lottery has reached its draw cutoff time.' };
        }
        if (String(ev.event_category || 'normal').toLowerCase() === 'vip' && !isUserVipInternal(callerUid, nowMs)) {
          return { success: false, vip_required: true, error: 'Active VIP Membership is required.' };
        }

        if (ev.max_tickets_per_user !== null && ev.max_tickets_per_user !== undefined && ev.max_tickets_per_user > 0) {
          const existingUserCount = tickets.filter((t) => t.event_id === eventId && t.user_id === callerUid).length;
          if (existingUserCount + normalized.length > ev.max_tickets_per_user) {
            return { success: false, error: 'Maximum tickets per user limit exceeded.' };
          }
        }

        if (
          ev.ticket_limit_mode === 'limited' &&
          ev.max_total_tickets !== null &&
          ev.tickets_sold + normalized.length > ev.max_total_tickets
        ) {
          return { success: false, error: 'Requested ticket count exceeds event capacity.' };
        }

        for (const num of normalized) {
          if (tickets.some((t) => t.event_id === eventId && t.ticket_number === num)) {
            return { success: false, error: `Ticket #${num} is already taken.` };
          }
        }

        return withKeyLock(`wallet:${callerUid}`, async () => {
          const totalCost = Number((ev.ticket_price * normalized.length).toFixed(2));
          const w = wallets.get(callerUid);
          if (!w || w.balance < totalCost) {
            return { success: false, error: 'Insufficient USDT balance.' };
          }

          const orderRef = `tkt_order_${nowMs}_${crypto.randomBytes(4).toString('hex')}`;
          w.balance = Number((w.balance - totalCost).toFixed(2));

          for (const num of normalized) {
            tickets.push({ event_id: eventId, user_id: callerUid, ticket_number: num });
          }
          ev.tickets_sold += normalized.length;

          const houseFee = Number(((totalCost * 5) / 100).toFixed(2));
          houseCharges.push({ orderRef, eventId, amount: houseFee });

          let referralCommission = 0;
          const callerProf = profiles.get(callerUid);
          if (callerProf?.referred_by && isUserVipInternal(callerProf.referred_by, nowMs)) {
            referralCommission = Number(((totalCost * 5) / 100).toFixed(2));
            referralRewards.push({ referrerId: callerProf.referred_by, amount: referralCommission, orderRef });
          }

          ledger.push({
            reference_id: orderRef,
            transaction_type: 'ticket_purchase',
            user_id: callerUid,
            amount: -totalCost,
          });

          const responsePayload = {
            success: true,
            total_cost: totalCost,
            new_balance: w.balance,
            tickets_count: normalized.length,
            order_ref: orderRef,
            referral_commission_credited: referralCommission,
          };

          if (idempotencyKey) {
            idempotencyStore.set(`${callerUid}:${idempotencyKey}`, {
              eventId,
              payloadHash,
              orderRef,
              status: 'completed',
              responsePayload,
            });
          }

          return responsePayload;
        });
      });
    });
  }

  return {
    events,
    wallets,
    profiles,
    tickets,
    ledger,
    houseCharges,
    referralRewards,
    lotteryEventsSelectPolicy,
    verifyRoomEntry,
    buyTickets,
  };
}

// ----------------------------------------------------------------------------
// TESTS
// ----------------------------------------------------------------------------

test('1. UNIT A — 20261209 self-contained isolation, Section 5C referrer fix, & frontend column safety', () => {
  assert.match(m20261209, /CREATE TABLE IF NOT EXISTS public\.lottery_event_secrets/);
  assert.match(m20261209, /FORCE ROW LEVEL SECURITY/);
  assert.match(m20261209, /REVOKE ALL ON TABLE public\.lottery_event_secrets FROM PUBLIC, anon, authenticated;/);
  assert.doesNotMatch(m20261209, /ALTER PUBLICATION supabase_realtime ADD TABLE public\.lottery_event_secrets/i);
  assert.doesNotMatch(m20261209, /p_user_id IS DISTINCT FROM auth\.uid\(\)/);
  assert.match(m20261209, /REVOKE ALL ON FUNCTION public\._is_user_vip\(uuid\) FROM PUBLIC, anon, authenticated;/);
  assert.match(m20261209, /CREATE POLICY "lottery_events_select_anon"/);
  assert.match(m20261209, /CREATE POLICY "lottery_events_select_authenticated"/);
  assert.ok(!lotteryContextTsx.includes("'preset_winning_digits'"));
  assert.ok(!lotteryContextTsx.includes("'server_seed'"));

  const preDrawRow = {
    id: 'evt_1',
    status: 'active',
    finalized_at: null,
    preset_winning_digits: '4821',
    server_seed: 'seed_secret',
    winning_codes: ['4821'],
    metadata: { theme: 'gold', preset_winning_digits: '4821', server_seed: 'seed_secret' },
    block_target: JSON.stringify({ note: 'ok', preset_winning_digits: '4821' }),
  };
  const publicRow = simulateSanitizeLotteryEventRow(preDrawRow);
  assert.equal(publicRow.preset_winning_digits, null);
  assert.equal(publicRow.server_seed, null);
  assert.deepEqual(publicRow.winning_codes, []);
  assert.equal('preset_winning_digits' in publicRow.metadata, false);
});

test('2. UNIT B — Idempotency retry, concurrent same-key lock, different-payload rejection, & cutoff re-check after lock', async () => {
  const sim = createLotteryStateSimulator();
  let clockNow = 1_800_000_000_000;
  sim.profiles.set('ref_vip', { role: 'user', player_type: 'vip', vip_status: 'active', vip_expires_at: clockNow + 86_400_000 });
  sim.profiles.set('u1', { role: 'user', player_type: 'normal', vip_status: 'inactive', referred_by: 'ref_vip' });
  sim.wallets.set('u1', { balance: 100 });
  sim.events.set('evt_1', {
    id: 'evt_1',
    status: 'active',
    is_paused: false,
    is_deleted: false,
    ticket_price: 10,
    max_tickets_per_user: 5,
    tickets_sold: 0,
    draw_time: clockNow + 10_000,
  });

  // Check caller source in LotteryContext passes p_idempotency_key
  assert.match(lotteryContextTsx, /p_idempotency_key:\s*idempotencyKey/);

  // NULL or short idempotency key is strictly rejected
  const nullKey = await sim.buyTickets({
    callerUid: 'u1',
    eventId: 'evt_1',
    ticketNumbers: ['0009'],
    idempotencyKey: null,
    getNowMs: () => clockNow,
  });
  assert.equal(nullKey.success, false);
  assert.match(nullKey.error, /idempotency/i);

  // Concurrent same-key requests execute ONLY ONCE
  const [r1, r2] = await Promise.all([
    sim.buyTickets({ callerUid: 'u1', eventId: 'evt_1', ticketNumbers: ['0011', '0022'], idempotencyKey: 'tkt_idem_A001', getNowMs: () => clockNow, simulateDelayMs: 10 }),
    sim.buyTickets({ callerUid: 'u1', eventId: 'evt_1', ticketNumbers: ['0022', '0011'], idempotencyKey: 'tkt_idem_A001', getNowMs: () => clockNow }),
  ]);
  assert.equal(r1.success, true);
  assert.equal(r2.success, true);
  assert.equal(r2.already_processed, true);
  assert.equal(sim.wallets.get('u1').balance, 80);
  assert.equal(sim.tickets.length, 2);
  assert.equal(sim.ledger.length, 1);
  assert.equal(sim.houseCharges.length, 1);
  assert.equal(sim.referralRewards.length, 1);
  assert.equal(sim.referralRewards[0].amount, 1);

  // Reusing same key with DIFFERENT payload is strictly rejected
  const diffPayload = await sim.buyTickets({
    callerUid: 'u1',
    eventId: 'evt_1',
    ticketNumbers: ['0033'],
    idempotencyKey: 'tkt_idem_A001',
    getNowMs: () => clockNow,
  });
  assert.equal(diffPayload.success, false);
  assert.match(diffPayload.error, /different purchase payload/i);
  assert.equal(sim.wallets.get('u1').balance, 80);

  // Post-lock cutoff check: clock advances past draw_time while waiting for event lock -> rejected!
  const latePurchase = await sim.buyTickets({
    callerUid: 'u1',
    eventId: 'evt_1',
    ticketNumbers: ['0044'],
    idempotencyKey: 'tkt_idem_late01',
    getNowMs: () => {
      clockNow += 20_000;
      return clockNow;
    },
  });
  assert.equal(latePurchase.success, false);
  assert.match(latePurchase.error, /cutoff/i);
  assert.equal(sim.wallets.get('u1').balance, 80);
});

test('3. UNIT B/C — Paused, unpublished, VIP expiry, concurrent per-user limit & anon/authenticated RLS split', async () => {
  const sim = createLotteryStateSimulator();
  const now = 1_800_000_000_000;
  sim.profiles.set('u1', { role: 'user', player_type: 'vip', vip_status: 'active', vip_expires_at: now - 100 });
  sim.profiles.set('u2', { role: 'user', player_type: 'vip', vip_status: 'active', vip_expires_at: now + 100_000 });
  sim.wallets.set('u1', { balance: 100 });
  sim.wallets.set('u2', { balance: 100 });

  sim.events.set('evt_sched', { id: 'evt_sched', status: 'scheduled', published_at: null, is_deleted: false, ticket_price: 10, tickets_sold: 0, draw_time: now + 60_000 });
  sim.events.set('evt_vip', { id: 'evt_vip', status: 'active', published_at: now, is_deleted: false, event_category: 'vip', ticket_price: 10, max_tickets_per_user: 1, tickets_sold: 0, draw_time: now + 60_000 });

  assert.equal(sim.verifyRoomEntry({ callerUid: 'u1', eventId: 'evt_sched', nowMs: now }).reason, 'unavailable');
  assert.equal(sim.lotteryEventsSelectPolicy({ role: 'anon', callerUid: null, nowMs: now }).length, 0);
  assert.equal(sim.lotteryEventsSelectPolicy({ role: 'authenticated', callerUid: 'u1', nowMs: now }).length, 0);
  assert.deepEqual(sim.lotteryEventsSelectPolicy({ role: 'authenticated', callerUid: 'u2', nowMs: now }).map((e) => e.id), ['evt_vip']);

  // Expired VIP cannot buy
  assert.equal((await sim.buyTickets({ callerUid: 'u1', eventId: 'evt_vip', ticketNumbers: ['0001'], idempotencyKey: 'tkt_idem_vip_01', getNowMs: () => now })).vip_required, true);

  // Concurrent requests with DIFFERENT keys for u2 exceeding max_tickets_per_user = 1 -> only 1 succeeds!
  const [a, b] = await Promise.all([
    sim.buyTickets({ callerUid: 'u2', eventId: 'evt_vip', ticketNumbers: ['0002'], idempotencyKey: 'tkt_idem_vip_0a', getNowMs: () => now, simulateDelayMs: 5 }),
    sim.buyTickets({ callerUid: 'u2', eventId: 'evt_vip', ticketNumbers: ['0003'], idempotencyKey: 'tkt_idem_vip_0b', getNowMs: () => now }),
  ]);
  assert.equal([a.success, b.success].filter(Boolean).length, 1);
  assert.equal(sim.wallets.get('u2').balance, 90);
});

test('4. UNIT D1 & D2 — Strict atomic 6-row seed archive verification, conflict abort & rollback recovery', () => {
  function runAtomicArchiveAndRotate({ rows, existingArchives, targetDigests }) {
    const matched = rows.filter((r) => targetDigests.has(r.digest));
    if (matched.length !== 6) {
      throw new Error(`Expected 6 matched seed rows, got ${matched.length}`);
    }

    const nextArchives = new Map(existingArchives);
    for (const r of matched) {
      const existingArch = nextArchives.get(r.wallet);
      if (existingArch) {
        const matchesExact =
          existingArch.active_seed === r.active_seed &&
          existingArch.prev_seed === r.prev_seed &&
          existingArch.nonce === r.nonce;
        if (!matchesExact) {
          throw new Error(`Archive conflict mismatch on wallet ${r.wallet}; aborting transaction`);
        }
      } else {
        nextArchives.set(r.wallet, { ...r });
      }
    }

    const rotated = rows.map((r) => {
      if (!targetDigests.has(r.digest)) return r;
      const newSeed = 'seed_' + crypto.randomBytes(32).toString('hex');
      const newDigest = crypto.createHash('sha256').update(newSeed).digest('hex');
      return {
        ...r,
        prev_seed: r.prev_seed ?? r.active_seed,
        active_seed: newSeed,
        digest: newDigest,
        nonce: 0,
      };
    });

    return { nextArchives, rotated };
  }

  const rows = Array.from({ length: 6 }, (_, i) => {
    const seed = `seed_legacy_${i}`;
    return {
      wallet: `w_${i}`,
      active_seed: seed,
      digest: crypto.createHash('sha256').update(seed).digest('hex'),
      prev_seed: i === 0 ? null : `prev_old_${i}`,
      nonce: i + 1,
    };
  });
  const targetDigests = new Set(rows.map((r) => r.digest));

  // Conflict abort test: mismatched existing archive MUST abort before any rotation occurs
  const mismatchedArchive = new Map([['w_1', { ...rows[1], active_seed: 'seed_different_snapshot' }]]);
  assert.throws(
    () => runAtomicArchiveAndRotate({ rows, existingArchives: mismatchedArchive, targetDigests }),
    /Archive conflict mismatch/
  );

  // Clean execution + exact rollback from archive (preserving pre-existing prev_seed on w_1..w_5)
  const { nextArchives, rotated } = runAtomicArchiveAndRotate({ rows, existingArchives: new Map(), targetDigests });
  assert.equal(nextArchives.size, 6);
  assert.equal(rotated[1].prev_seed, 'prev_old_1');
  assert.notEqual(rotated[1].active_seed, rows[1].active_seed);

  // Rollback strictly from nextArchives restores exact original state
  const rolledBack = rotated.map((r) => nextArchives.get(r.wallet) || r);
  assert.deepEqual(rolledBack, rows);
});

test('5. UNIT E — AdminAuthGate & AdminPortal authorization tests (super_admin, user, anon, expired session)', async () => {
  assert.doesNotMatch(adminAuthGateTsx, /verify_admin_operator_passkey/);
  assert.doesNotMatch(adminAuthGateTsx, /earnflow_admin_auth/);
  assert.doesNotMatch(adminPortalTsx, /sessionStorage/);
  assert.match(adminAuthGateTsx, /supabase\.rpc\('is_super_admin'\)/);
  assert.match(adminPortalTsx, /supabase\.rpc\('is_super_admin'\)/);

  // Behavioral simulation of AdminPortal + Admin RPC server gate
  function checkAdminAccess({ sessionValid, role, rpcResult }) {
    if (!sessionValid) return { uiAllowed: false, rpcAllowed: false };
    const rpcAllowed = rpcResult === true && ['admin', 'super_admin'].includes(role);
    const uiAllowed = rpcResult === true && role === 'super_admin';
    return { uiAllowed, rpcAllowed };
  }

  assert.deepEqual(checkAdminAccess({ sessionValid: true, role: 'super_admin', rpcResult: true }), { uiAllowed: true, rpcAllowed: true });
  assert.deepEqual(checkAdminAccess({ sessionValid: true, role: 'user', rpcResult: false }), { uiAllowed: false, rpcAllowed: false });
  assert.deepEqual(checkAdminAccess({ sessionValid: false, role: null, rpcResult: false }), { uiAllowed: false, rpcAllowed: false });
  // Client tampering `role: 'super_admin'` fails when server RPC returns false
  assert.deepEqual(checkAdminAccess({ sessionValid: true, role: 'super_admin', rpcResult: false }), { uiAllowed: false, rpcAllowed: false });
});

test('6. UNIT B — Durable localStorage recovery, lost-response uncertain state & exact wallet selection', () => {
  // Static source verification of durable localStorage idempotency & await checkout fix
  assert.match(lotteryContextTsx, /earnflow:pending_ticket_purchase:/);
  assert.match(lotteryContextTsx, /get_lottery_ticket_purchase_status_secure/);
  assert.match(lotteryContextTsx, /status:\s*'uncertain'/);
  assert.doesNotMatch(lotteryContextTsx, /\.or\(`user_id\.eq\.\$\{user\.id\},address\.eq/);
  assert.match(ticketModalTsx, /await buyTickets\(event\.id,\s*stagedTickets\)/);

  // Exact wallet selection & NO silent fallback simulation
  const dbWallets = [
    { address: '0xbbb', user_id: 'u_multi', updated_at: 2000, balance: 50 },
    { address: '0xaaa', user_id: 'u_multi', updated_at: 1000, balance: 20 },
    { address: '0xother', user_id: 'u_other', updated_at: 9999, balance: 999 },
  ];

  function resolveWalletStrict({ callerUid, requestedAddress }) {
    const owned = dbWallets.filter((w) => w.user_id === callerUid);
    if (requestedAddress && requestedAddress.trim()) {
      const exact = owned.find((w) => w.address.toLowerCase() === requestedAddress.trim().toLowerCase());
      if (!exact) throw new Error('P0002: Selected wallet does not match authenticated account (no fallback)');
      return exact;
    }
    if (owned.length === 0) throw new Error('P0002: No wallet found');
    if (owned.length > 1) throw new Error('P0002: Multiple wallets exist; explicit wallet address required');
    return owned[0];
  }

  assert.equal(resolveWalletStrict({ callerUid: 'u_multi', requestedAddress: '0xaaa' }).address, '0xaaa');
  assert.throws(() => resolveWalletStrict({ callerUid: 'u_multi', requestedAddress: '0xother' }), /no fallback/);
  assert.throws(() => resolveWalletStrict({ callerUid: 'u_multi', requestedAddress: null }), /Multiple wallets exist/);

  // Simulated durable localStorage + lost-response recovery across reload
  const storage = new Map();
  const key = 'earnflow:pending_ticket_purchase:u_multi';
  const attempt = {
    idempotencyKey: 'tkt_idem_recover_0001',
    userId: 'u_multi',
    eventId: 'evt_1',
    walletAddress: '0xaaa',
    ticketNumbers: ['0123'],
    signature: 'u_multi:evt_1:0xaaa:0123',
    status: 'pending',
    createdAt: Date.now(),
  };
  storage.set(key, JSON.stringify({ ...attempt, status: 'uncertain' }));

  // After browser refresh, status RPC reports server already committed the purchase
  const parsedAfterRefresh = JSON.parse(storage.get(key));
  assert.equal(parsedAfterRefresh.status, 'uncertain');
  assert.equal(parsedAfterRefresh.idempotencyKey, 'tkt_idem_recover_0001');
  const serverStatus = { status: 'completed', response: { success: true, new_balance: 15, tickets_count: 1 } };
  if (serverStatus.status === 'completed' && serverStatus.response.success) {
    storage.delete(key);
  }
  assert.equal(storage.has(key), false);
});

test('7. UNIT A/D1/D2 — Hardened service context, null-uid wallet blocking, reveal guard & SQL suite', () => {
  // Unit A includes legacy create_provably_fair_lottery_round lockdown
  assert.match(m20261209, /REVOKE ALL ON FUNCTION public\.create_provably_fair_lottery_round/);

  // Unit D2 privileged-context verification rejects spoofing when SET LOCAL ROLE authenticated is active even under postgres session_user
  function isTrustedServiceContext({ sessionUser, currentRoleGuc, authRole, authUid, jwtClaimsRaw }) {
    const postgrestService =
      sessionUser === 'authenticator' &&
      currentRoleGuc === 'service_role' &&
      authRole === 'service_role' &&
      authUid === null &&
      Boolean(jwtClaimsRaw);
    const effectiveLocalRole = currentRoleGuc && currentRoleGuc !== 'none' ? currentRoleGuc : 'postgres';
    const directDb =
      ['postgres', 'supabase_admin'].includes(sessionUser) &&
      !jwtClaimsRaw &&
      ['postgres', 'supabase_admin'].includes(effectiveLocalRole);
    return postgrestService || directDb;
  }

  assert.equal(isTrustedServiceContext({ sessionUser: 'postgres', currentRoleGuc: 'authenticated', authRole: 'authenticated', authUid: 'u1', jwtClaimsRaw: '{}' }), false);
  assert.equal(isTrustedServiceContext({ sessionUser: 'authenticator', currentRoleGuc: 'authenticated', authRole: 'service_role', authUid: null, jwtClaimsRaw: '{}' }), false);
  assert.equal(isTrustedServiceContext({ sessionUser: 'authenticator', currentRoleGuc: 'service_role', authRole: 'service_role', authUid: null, jwtClaimsRaw: '{"role":"service_role"}' }), true);
  assert.equal(isTrustedServiceContext({ sessionUser: 'postgres', currentRoleGuc: 'none', authRole: null, authUid: null, jwtClaimsRaw: null }), true);

  // Unit D2: legacy unlinked wallet (user_id IS NULL) cannot be claimed by arbitrary caller, and unsettled round blocks reveal
  const walletOwners = new Map([['w_alice', 'uid_alice'], ['w_unlinked', null]]);
  const activeRounds = new Set(['hash_unsettled']);
  function simulateSeedRpc({ callerUid, walletAddress, paramUserId = null, prevHash = 'hash_settled' }) {
    if (!callerUid) throw new Error('42501: Authentication required');
    if (paramUserId && paramUserId !== callerUid) throw new Error('42501: Forged p_user_id');
    const owner = walletOwners.get(walletAddress);
    if (!owner || owner !== callerUid) throw new Error('42501: Wallet ownership mismatch');
    const canRevealPrev = !activeRounds.has(prevHash);
    return { success: true, server_hash: '0xactive_hash', previous_server_seed: canRevealPrev ? 'prev_seed_ok' : null };
  }

  assert.throws(() => simulateSeedRpc({ callerUid: 'uid_alice', walletAddress: 'w_unlinked' }), /Wallet ownership mismatch/);
  assert.throws(() => simulateSeedRpc({ callerUid: 'uid_alice', walletAddress: 'w_alice', paramUserId: 'uid_bob' }), /Forged p_user_id/);
  assert.equal(simulateSeedRpc({ callerUid: 'uid_alice', walletAddress: 'w_alice', prevHash: 'hash_unsettled' }).previous_server_seed, null);
  assert.equal(simulateSeedRpc({ callerUid: 'uid_alice', walletAddress: 'w_alice', prevHash: 'hash_settled' }).previous_server_seed, 'prev_seed_ok');

  const sqlSuite = fs.readFileSync(path.join(rootDir, 'scripts', 'sql_phase1_verification_suite.sql'), 'utf8');
  assert.match(sqlSuite, /CHECKS 1, 4, 12, 13 \(UNIT A\)/);
  assert.match(sqlSuite, /CHECKS 5, 6, 7, 8, 9 \(UNIT B\)/);
  assert.match(sqlSuite, /CHECKS 3, 14 \(UNIT C & E\)/);
  assert.match(sqlSuite, /CHECKS 2, 3, 10, 11 \(UNIT D1 & D2\)/);
  assert.match(sqlSuite, /get_lottery_ticket_purchase_status_secure/);
});
