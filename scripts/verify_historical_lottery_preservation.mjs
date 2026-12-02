/**
 * ============================================================================
 * REGRESSION TESTS: 20261209 HISTORICAL LOTTERY RESULT PRESERVATION & BACKFILL
 * ============================================================================
 * Deterministic offline behavioral simulation + structural SQL checks matching
 * `supabase/migrations/20261209_event_secret_isolation_and_advisor_fixes.sql`.
 * Zero Production queries, zero emails, zero mutations.
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

function clone(obj) {
  return structuredClone(obj);
}

const SECRET_META_KEYS = [
  'preset_winning_digits',
  'winning_codes',
  'target_winning_digits',
  'server_seed',
];

function stripSecretKeysFromObject(obj) {
  if (!obj || typeof obj !== 'object' || Array.isArray(obj)) return obj;
  const copy = { ...obj };
  for (const k of SECRET_META_KEYS) {
    delete copy[k];
  }
  return copy;
}

/**
 * Exact behavioral mirror of `is_finalized` predicate in 20261209
 * `sanitize_lottery_event_public_row()` and the existing-row `UPDATE`.
 */
function isEventFinalizedForPublicOutputs(row) {
  const status = String(row.status || '').trim().toLowerCase();
  return (
    row.finalized_at != null ||
    ((status === 'completed' || status === 'settled') && row.draw_executed_at != null)
  );
}

/**
 * Mirrors step 1 of 20261209: backfill `public.lottery_event_secrets`
 * from `public.lottery_events` BEFORE clearing source secret columns,
 * including `ON CONFLICT (event_id) DO UPDATE` re-run preservation.
 */
function simulateBackfillEventSecrets(events, existingSecrets = new Map()) {
  const secretsByEventId = existingSecrets;
  for (const le of events) {
    const meta =
      le.metadata && typeof le.metadata === 'object' && !Array.isArray(le.metadata) ? le.metadata : {};
    const nonEmptyStr = (v) => (typeof v === 'string' && v.trim() !== '' ? v.trim() : null);

    const excludedPreset =
      nonEmptyStr(le.preset_winning_digits) ??
      nonEmptyStr(meta.preset_winning_digits) ??
      nonEmptyStr(meta.target_winning_digits) ??
      null;

    const topCodesValid = Array.isArray(le.winning_codes) && le.winning_codes.length > 0;
    const metaCodesValid = Array.isArray(meta.winning_codes) && meta.winning_codes.length > 0;
    const excludedWinningCodes = topCodesValid
      ? clone(le.winning_codes)
      : metaCodesValid
        ? clone(meta.winning_codes)
        : Array.isArray(le.winning_codes)
          ? clone(le.winning_codes)
          : [];

    const excludedServerSeed = nonEmptyStr(le.server_seed) ?? nonEmptyStr(meta.server_seed) ?? null;

    const prior = secretsByEventId.get(le.id);
    if (!prior) {
      secretsByEventId.set(le.id, {
        event_id: le.id,
        preset_winning_digits: excludedPreset,
        winning_codes: excludedWinningCodes,
        server_seed: excludedServerSeed,
      });
    } else {
      // Exact mirror of ON CONFLICT (event_id) DO UPDATE SET ...
      secretsByEventId.set(le.id, {
        event_id: le.id,
        preset_winning_digits: excludedPreset ?? prior.preset_winning_digits,
        winning_codes:
          Array.isArray(excludedWinningCodes) && excludedWinningCodes.length > 0
            ? excludedWinningCodes
            : prior.winning_codes,
        server_seed: excludedServerSeed ?? prior.server_seed,
      });
    }
  }
  return secretsByEventId;
}

/**
 * Mirrors step 2 of 20261209: `sanitize_lottery_event_public_row()` trigger
 * and one-time backfill `UPDATE public.lottery_events`.
 */
function simulateSanitizePublicEventRow(rawRow) {
  const row = clone(rawRow);
  row.preset_winning_digits = null;
  row.server_seed = null;
  row.metadata = stripSecretKeysFromObject(row.metadata);

  if (typeof row.block_target === 'string' && row.block_target.trim().startsWith('{')) {
    try {
      const parsed = JSON.parse(row.block_target);
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
        row.block_target = JSON.stringify(stripSecretKeysFromObject(parsed));
      }
    } catch {
      // Preserve opaque non-JSON block_target
    }
  }

  if (!isEventFinalizedForPublicOutputs(row)) {
    row.winning_codes = [];
    row.winning_digits = null;
    row.draw_result_codes = [];
    row.draw_result_details = {};
    row.revealed_seed = null;
  }

  return row;
}

function makeFixture(overrides = {}) {
  return {
    id: 'evt-1',
    status: 'completed',
    preset_winning_digits: '4821',
    winning_codes: ['4821', '9012'],
    server_seed: 'seed_secret_abc123',
    winning_digits: '4821',
    draw_result_codes: ['4821', '9012'],
    draw_result_details: { winners: 2, total_payout: 250 },
    revealed_seed: 'seed_secret_abc123',
    draw_executed_at: '2026-11-10T12:00:00Z',
    finalized_at: '2026-11-10T12:00:05Z',
    metadata: {
      room: 'VIP',
      preset_winning_digits: '4821',
      winning_codes: ['4821', '9012'],
      server_seed: 'seed_secret_abc123',
    },
    block_target: JSON.stringify({ height: 100, preset_winning_digits: '4821' }),
    ...overrides,
  };
}

test('1. Completed finalized event preserves draw outputs while isolating pre-draw secrets', () => {
  const evt = makeFixture({ id: 'evt-completed', status: 'completed' });
  const secrets = simulateBackfillEventSecrets([evt]);
  const sanitized = simulateSanitizePublicEventRow(evt);

  assert.equal(secrets.get('evt-completed').preset_winning_digits, '4821');
  assert.equal(secrets.get('evt-completed').server_seed, 'seed_secret_abc123');
  assert.equal(sanitized.preset_winning_digits, null);
  assert.equal(sanitized.server_seed, null);
  assert.equal(sanitized.metadata.preset_winning_digits, undefined);
  assert.equal(sanitized.metadata.room, 'VIP');
  assert.equal(JSON.parse(sanitized.block_target).preset_winning_digits, undefined);
  assert.equal(sanitized.winning_digits, '4821');
  assert.deepEqual(sanitized.winning_codes, ['4821', '9012']);
  assert.deepEqual(sanitized.draw_result_codes, ['4821', '9012']);
  assert.deepEqual(sanitized.draw_result_details, { winners: 2, total_payout: 250 });
  assert.equal(sanitized.revealed_seed, 'seed_secret_abc123');
});

test('2. Settled finalized event preserves draw outputs and revealed seed', () => {
  const evt = makeFixture({ id: 'evt-settled', status: 'settled' });
  const sanitized = simulateSanitizePublicEventRow(evt);

  assert.equal(sanitized.winning_digits, '4821');
  assert.deepEqual(sanitized.draw_result_codes, ['4821', '9012']);
  assert.deepEqual(sanitized.draw_result_details, { winners: 2, total_payout: 250 });
  assert.equal(sanitized.revealed_seed, 'seed_secret_abc123');
});

test('3 & 4. Deleted event with finalized_at IS NOT NULL and historical winning results preserves all draw outputs', () => {
  const deletedFinalized = makeFixture({
    id: 'evt-deleted-finalized',
    status: 'deleted',
    finalized_at: '2026-10-01T18:30:00Z',
    draw_executed_at: '2026-10-01T18:30:00Z',
    winning_digits: '7390',
    winning_codes: ['7390'],
    draw_result_codes: ['7390'],
    draw_result_details: { position_1: '7390', payout: 500 },
    revealed_seed: 'seed_historical_revealed_xyz',
  });

  const secrets = simulateBackfillEventSecrets([deletedFinalized]);
  const sanitized = simulateSanitizePublicEventRow(deletedFinalized);

  // Secret table retains secret copy
  assert.equal(secrets.get('evt-deleted-finalized').preset_winning_digits, '4821');
  assert.equal(secrets.get('evt-deleted-finalized').server_seed, 'seed_secret_abc123');

  // Public row strips secret columns/keys cleanly YET preserves every finalized historical draw field
  assert.equal(sanitized.preset_winning_digits, null);
  assert.equal(sanitized.server_seed, null);
  assert.equal(sanitized.winning_digits, '7390');
  assert.deepEqual(sanitized.winning_codes, ['7390']);
  assert.deepEqual(sanitized.draw_result_codes, ['7390']);
  assert.deepEqual(sanitized.draw_result_details, { position_1: '7390', payout: 500 });
  assert.equal(sanitized.revealed_seed, 'seed_historical_revealed_xyz');
});

test('5. Non-finalized deleted event isolates secrets and sanitizes unfinalized public output columns', () => {
  const deletedUnfinalized = makeFixture({
    id: 'evt-deleted-unfinalized',
    status: 'deleted',
    finalized_at: null,
    draw_executed_at: null,
    revealed_seed: null,
    winning_digits: null,
    draw_result_codes: [],
    draw_result_details: {},
  });

  const secrets = simulateBackfillEventSecrets([deletedUnfinalized]);
  const sanitized = simulateSanitizePublicEventRow(deletedUnfinalized);

  assert.deepEqual(secrets.get('evt-deleted-unfinalized').winning_codes, ['4821', '9012']);
  assert.deepEqual(sanitized.winning_codes, []);
  assert.equal(sanitized.winning_digits, null);
  assert.deepEqual(sanitized.draw_result_codes, []);
  assert.deepEqual(sanitized.draw_result_details, {});
  assert.equal(sanitized.revealed_seed, null);
});

test('6. Active non-finalized event hides pre-draw codes/seeds from public row while preserving secrets in lottery_event_secrets', () => {
  const activeEvt = makeFixture({
    id: 'evt-active',
    status: 'active',
    finalized_at: null,
    draw_executed_at: null,
    winning_codes: ['9999'],
    winning_digits: '9999', // Must be scrubbed from public table prior to finalization
    draw_result_codes: ['9999'],
    draw_result_details: { leaked: true },
    revealed_seed: 'seed_secret_abc123',
  });

  const secrets = simulateBackfillEventSecrets([activeEvt]);
  const sanitized = simulateSanitizePublicEventRow(activeEvt);

  assert.equal(secrets.get('evt-active').preset_winning_digits, '4821');
  assert.deepEqual(secrets.get('evt-active').winning_codes, ['9999']);
  assert.equal(secrets.get('evt-active').server_seed, 'seed_secret_abc123');

  assert.deepEqual(sanitized.winning_codes, []);
  assert.equal(sanitized.winning_digits, null);
  assert.deepEqual(sanitized.draw_result_codes, []);
  assert.deepEqual(sanitized.draw_result_details, {});
  assert.equal(sanitized.revealed_seed, null);
});

test('7. Event with draw_executed_at IS NOT NULL: preserves legacy completed/settled, does not bypass active guard', () => {
  const completedWithDrawExecOnly = makeFixture({
    id: 'evt-exec-completed',
    status: 'completed',
    finalized_at: null,
    draw_executed_at: '2026-10-15T10:00:00Z',
  });
  const sanitizedCompleted = simulateSanitizePublicEventRow(completedWithDrawExecOnly);
  assert.equal(sanitizedCompleted.winning_digits, '4821');
  assert.deepEqual(sanitizedCompleted.draw_result_codes, ['4821', '9012']);

  // An active/processing row with draw_executed_at but finalized_at IS NULL must NOT leak draw outputs
  const activeWithDrawExec = makeFixture({
    id: 'evt-exec-active',
    status: 'processing',
    finalized_at: null,
    draw_executed_at: '2026-12-01T10:00:00Z',
  });
  const sanitizedActive = simulateSanitizePublicEventRow(activeWithDrawExec);
  assert.equal(sanitizedActive.winning_digits, null);
  assert.deepEqual(sanitizedActive.winning_codes, []);
  assert.deepEqual(sanitizedActive.draw_result_codes, []);
});

test('8. Secret backfill runs before source-column sanitization, preserves metadata-only codes, and matches 20261209 SQL', () => {
  // Reproduces the Production finding: winning_codes stored only inside metadata JSON
  const metadataOnlyCodesEvt = makeFixture({
    id: 'evt-meta-only',
    status: 'deleted',
    finalized_at: null,
    draw_executed_at: null,
    winning_codes: [],
    metadata: {
      winning_codes: ['3141'],
    },
  });

  const secrets = simulateBackfillEventSecrets([metadataOnlyCodesEvt]);
  const sanitized = simulateSanitizePublicEventRow(metadataOnlyCodesEvt);

  assert.deepEqual(secrets.get('evt-meta-only').winning_codes, ['3141']);
  assert.equal(sanitized.metadata.winning_codes, undefined);
  assert.deepEqual(sanitized.winning_codes, []);

  // Verify actual SQL order and predicate in 20261209
  const sql = fs.readFileSync(
    'supabase/migrations/20261209_event_secret_isolation_and_advisor_fixes.sql',
    'utf8'
  );
  const backfillIdx = sql.indexOf('INSERT INTO public.lottery_event_secrets');
  const sanitizeTriggerIdx = sql.indexOf('CREATE OR REPLACE FUNCTION public.sanitize_lottery_event_public_row()');
  const cleanupUpdateIdx = sql.indexOf('UPDATE public.lottery_events');

  assert.ok(backfillIdx > 0 && sanitizeTriggerIdx > backfillIdx && cleanupUpdateIdx > sanitizeTriggerIdx,
    'Secret backfill MUST execute before sanitization trigger creation and source cleanup UPDATE');
  assert.ok(sql.includes("le.metadata->'winning_codes'"), 'Backfill must rescue metadata-only winning_codes');
  assert.ok(sql.includes('NEW.finalized_at IS NOT NULL'), 'Trigger must preserve any row with finalized_at IS NOT NULL');
  assert.ok(
    sql.includes("lower(COALESCE(status, '')) IN ('completed', 'settled') AND draw_executed_at IS NOT NULL"),
    'Cleanup UPDATE must preserve finalized_at IS NOT NULL and completed/settled draw_executed_at rows'
  );
  assert.ok(!sql.includes("lower(COALESCE(NEW.status, '')) IN ('completed', 'settled')\n    AND NEW.finalized_at IS NOT NULL"));
});

test('9. Idempotent migration re-run (ON CONFLICT DO UPDATE) and null/opaque metadata & block_target edge cases', () => {
  const legacyEvt = makeFixture({
    id: 'evt-idempotent',
    status: 'deleted',
    finalized_at: '2026-11-20T09:00:00Z',
    preset_winning_digits: '  0420  ',
    server_seed: 'seed_preserve_me',
    winning_codes: ['0420'],
    block_target: 'opaque-legacy-block-hash',
  });

  // Pass 1: Backfill then sanitize public row
  const secretStore = simulateBackfillEventSecrets([legacyEvt]);
  const afterPass1 = simulateSanitizePublicEventRow(legacyEvt);
  assert.equal(afterPass1.block_target, 'opaque-legacy-block-hash');
  assert.equal(afterPass1.preset_winning_digits, null);
  assert.equal(afterPass1.server_seed, null);

  // Pass 2: Simulate re-running backfill after public columns are already NULL / stripped
  simulateBackfillEventSecrets([afterPass1], secretStore);
  const retained = secretStore.get('evt-idempotent');
  assert.equal(retained.preset_winning_digits, '0420', 'Re-run must not clobber preset_winning_digits with NULL');
  assert.deepEqual(retained.winning_codes, ['0420'], 'Re-run must not clobber winning_codes on non-finalized/sanitized rows');
  assert.equal(retained.server_seed, 'seed_preserve_me', 'Re-run must not clobber server_seed with NULL');

  // Whitespace-only strings & null metadata should map cleanly to NULL without crashing
  const emptyStringsEvt = makeFixture({
    id: 'evt-empty-strings',
    preset_winning_digits: '   ',
    server_seed: ' ',
    winning_codes: [],
    metadata: null,
    block_target: null,
    finalized_at: null,
    draw_executed_at: null,
  });
  simulateBackfillEventSecrets([emptyStringsEvt], secretStore);
  assert.equal(secretStore.get('evt-empty-strings').preset_winning_digits, null);
  assert.equal(secretStore.get('evt-empty-strings').server_seed, null);
  assert.deepEqual(secretStore.get('evt-empty-strings').winning_codes, []);

  const sanitizedNullMeta = simulateSanitizePublicEventRow(emptyStringsEvt);
  assert.equal(sanitizedNullMeta.metadata, null);
  assert.equal(sanitizedNullMeta.block_target, null);
});
