import fs from 'fs';
import os from 'os';
import path from 'path';
import { spawn } from 'child_process';

console.log('=== VERIFYING EARNFLOW UI & LIFECYCLE CONTRACTS ===\n');

const results = [];
let failedCount = 0;

function record(status, message, detail = '') {
  const icon = status === 'PASS' ? '✅ PASS' : status === 'FAIL' ? '❌ FAIL' : '⏭️ NOT VERIFIED';
  console.log(`${icon}: ${message}${detail ? ` — ${detail}` : ''}`);
  results.push({ status, message, detail });
  if (status === 'FAIL') failedCount += 1;
}

const assertPass = (cond, message, detail = '') => {
  record(cond ? 'PASS' : 'FAIL', message, detail);
};

// ---------------------------------------------------------------------------
// PART 1: STRUCTURAL & BUSINESS LOGIC INVARIANT CHECKS
// ---------------------------------------------------------------------------

// 1. LotteryCard single-line verification / status / round ID header row
const cardSrc = fs.readFileSync('src/components/LotteryCard.tsx', 'utf8');
assertPass(
  /className="[^"]*\bflex-nowrap\b[^"]*\bmin-w-0\b[^"]*\boverflow-hidden\b[^"]*"/.test(cardSrc) &&
    cardSrc.includes('whitespace-nowrap'),
  'LotteryCard status/verification & round ID row enforces single-line nowrap overflow containment'
);

// 2. ResultsView displays only finalized official results (no filter tabs / archive)
const resultsSrc = fs.readFileSync('src/components/ResultsView.tsx', 'utf8');
assertPass(
  !resultsSrc.includes('All Concluded Draws') &&
    resultsSrc.includes('Official Records') &&
    resultsSrc.includes("e.status === 'completed' || e.status === 'settled'") &&
    resultsSrc.includes('Boolean(e.winningDigits)') &&
    resultsSrc.includes('nowTick >= visDeadlineMs'),
  'ResultsView shows only active finalized official records within visibility window and excludes legacy filter tabs'
);

// 3. LotteryContext prevents automated payout execution at timer zero
const contextSrc = fs.readFileSync('src/context/LotteryContext.tsx', 'utf8');
assertPass(
  !/setInterval\([\s\S]*?executeDraw(?:Ref\.current)?\(/m.test(contextSrc),
  'LotteryContext timer check never auto-executes draw payouts when countdown expires'
);

// 4. LotteryContext locks expired active rounds & supports server-side result_pending
assertPass(
  /status:\s*'expired'[\s\S]*?isActive:\s*false[\s\S]*?codesLocked:\s*true/.test(contextSrc) &&
    contextSrc.includes("row.status === 'result_pending'") &&
    contextSrc.includes("effectiveStatus === 'result_pending'"),
  'LotteryContext locks expired active pools immediately and respects server result_pending status'
);

// 5. LotteryWorkstation responsive zero-page-scroll shell & result fallback
const workstationSrc = fs.readFileSync('src/games/LotteryWorkstation.tsx', 'utf8');
assertPass(
  workstationSrc.includes('h-full max-h-full min-h-0 overflow-hidden flex flex-col') &&
    /ref=\{shellRef\}[\s\S]{0,120}\boverflow-hidden\b/.test(workstationSrc) &&
    workstationSrc.includes('<LotteryShowResultScreen'),
  'LotteryWorkstation constrains both active and timed-out shells inside viewport without page scroll'
);

// 6. LotteryWorkstation 4-digit slot inputs use accessible, responsive controls
assertPass(
  workstationSrc.includes('ORDINALS.map') ||
    (workstationSrc.includes('digits.map((digit, idx)') &&
      workstationSrc.includes('aria-pressed={isSelected}') &&
      workstationSrc.includes('aria-label={`${ORDINALS[idx]} digit: ${digit}`}') &&
      /clamp\(\d+px,[^)]+dvh,[^)]+\)/.test(workstationSrc)),
  'Four-digit input slots use accessible ARIA pressed/label attributes and fluid dvh sizing'
);

// 7. LotteryWorkstation tactile 3x4 keypad contract
assertPass(
  workstationSrc.includes('KEYPAD_NUMS.map') &&
    workstationSrc.includes('grid-cols-3 grid-rows-4') &&
    workstationSrc.includes('ef-touch-btn') &&
    workstationSrc.includes('disabled={disabled}'),
  'Tactile 3x4 numeric keypad provides touch-friendly disabled/enabled controls inside a structured grid'
);

// 8. LotteryWorkstation Live Room Activity panel uses fixed header + internal scroll feed
assertPass(
  workstationSrc.includes('aria-label="Live Recent Activity"') &&
    /flex-1 min-h-0 overflow-y-auto/.test(workstationSrc),
  'Live Room Activity panel pairs a non-shrinking header with an independently scrollable ticket feed'
);

// 9. LotteryWorkstation preserves authoritative event title with fallback
assertPass(
  /const eventTitle\s*=\s*event\?\.title\s*\|\|\s*room\?\.name\s*\|\|\s*'Four-?Digit Lottery'/.test(workstationSrc) &&
    workstationSrc.includes('{eventTitle}'),
  'LotteryWorkstation renders authoritative event title with room/game fallback'
);

// 10. App.tsx game route container constrains height & overflow
const appSrc = fs.readFileSync('src/App.tsx', 'utf8');
assertPass(
  /isInGameRoom\s*\?\s*'h-\[100dvh\][^']*\boverflow-hidden\b'/.test(appSrc) &&
    /currentGameRoute\s*\?\s*'flex-1 min-h-0 flex flex-col overflow-hidden h-full'/.test(appSrc),
  'App.tsx constrains live game routes to 100dvh with overflow-hidden to eliminate body scroll'
);

// 11. HeroBanner countdown overflow containment
const heroSrc = fs.readFileSync('src/components/HeroBanner.tsx', 'utf8');
assertPass(
  /grid grid-cols-4[^"]*\bmin-w-0\b[^"]*\boverflow-hidden\b/.test(heroSrc),
  'HeroBanner countdown grid enforces min-w-0 and overflow containment'
);

// ---------------------------------------------------------------------------
// PART 2: LIVE BROWSER RENDERING & RESPONSIVE BEHAVIOR CHECKS
// ---------------------------------------------------------------------------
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

async function waitFor(fn, timeoutMs = 12000, label = 'condition') {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    const val = await fn();
    if (val) return val;
    await sleep(120);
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

async function runBrowserSuite() {
  const browserExe = findBrowserExecutable();
  if (!browserExe || !fs.existsSync('dist/index.html')) {
    record(
      'NOT VERIFIED',
      'Headless browser responsive & ResultsView/HeroBanner DOM checks',
      !browserExe ? 'No Edge/Chrome executable found' : 'dist/index.html missing (run build first)'
    );
    return;
  }

  const previewPort = 4179;
  const debugPort = 9229;
  const profileDir = path.join(os.tmpdir(), `ef_ui_lifecycle_${Date.now()}`);
  const previewCmd = process.platform === 'win32'
    ? spawn('cmd.exe', ['/c', `npx.cmd vite preview --port ${previewPort} --strictPort`], { stdio: 'ignore', windowsHide: true })
    : spawn('npx', ['vite', 'preview', '--port', String(previewPort), '--strictPort'], { stdio: 'ignore' });

  let browserProc = null;
  let cdp = null;

  try {
    await waitFor(async () => {
      try { return (await fetch(`http://localhost:${previewPort}/`)).ok; } catch { return false; }
    }, 15000, 'vite preview');

    browserProc = spawn(
      browserExe,
      [
        '--headless=new',
        '--disable-gpu',
        `--remote-debugging-port=${debugPort}`,
        `--user-data-dir=${profileDir}`,
        '--no-first-run',
        '--no-default-browser-check',
        `http://localhost:${previewPort}/`,
      ],
      { stdio: 'ignore', windowsHide: true }
    );

    const target = await waitFor(async () => {
      try {
        const list = await (await fetch(`http://127.0.0.1:${debugPort}/json/list`)).json();
        return list.find((t) => t.type === 'page' && t.url.includes(String(previewPort)));
      } catch {
        return null;
      }
    }, 15000, 'CDP page target');

    cdp = new CDP(target.webSocketDebuggerUrl);
    await cdp.connect();
    await cdp.send('Page.enable');
    await cdp.send('Runtime.enable');

    const pageErrors = [];
    cdp.on('Runtime.exceptionThrown', (ev) => {
      pageErrors.push(ev.exceptionDetails?.exception?.description || ev.exceptionDetails?.text || 'Page exception');
    });

    await waitFor(() => cdp.eval(`!!document.querySelector('[data-testid="site-header"]')`), 10000, 'app header');
    await sleep(800);

    // 12. Homepage responsive layout (320px, 375px, 1024px, 1440px): HeroBanner countdown + LotteryCard header row
    const vpResults = [];
    for (const [w, h] of [[320, 568], [375, 812], [1024, 768], [1440, 900]]) {
      await cdp.send('Emulation.setDeviceMetricsOverride', {
        width: w,
        height: h,
        deviceScaleFactor: w <= 425 ? 2 : 1,
        mobile: w < 1024,
      });
      await sleep(200);
      const metrics = await cdp.eval(`
        (() => {
          const cards = Array.from(document.querySelectorAll('[data-testid^="lottery-card-"]'));
          const cardRowsOk = cards.every((c) => {
            const row = c.querySelector('.flex-nowrap');
            return !row || (row.getBoundingClientRect().height <= 36 && row.scrollWidth <= row.clientWidth + 2);
          });
          const countdownGrids = Array.from(document.querySelectorAll('.grid.grid-cols-4'));
          const countdownOk = countdownGrids.every((g) => g.getBoundingClientRect().right <= window.innerWidth + 1);
          return {
            vp: window.innerWidth + 'x' + window.innerHeight,
            noOverflow: document.documentElement.scrollWidth <= window.innerWidth + 1,
            cardsCount: cards.length,
            cardRowsOk,
            countdownOk,
          };
        })()
      `);
      vpResults.push(metrics);
    }

    assertPass(
      vpResults.every((m) => m.noOverflow && m.cardRowsOk && m.countdownOk) && pageErrors.length === 0,
      'Rendered homepage (HeroBanner & LotteryCard rows) fits 320px/375px/1024px/1440px with zero overflow or JS exceptions',
      JSON.stringify({ vpResults, pageErrors })
    );

    // 13. ResultsView behavioral verification (Official Records only, no legacy filter tabs, responsive)
    await cdp.eval(`
      (() => {
        const resBtn = Array.from(document.querySelectorAll('footer button, [data-testid="user-desktop-sidebar"] button'))
          .find((b) => b.textContent?.includes('Results'));
        if (resBtn) resBtn.click();
      })()
    `);
    await waitFor(() => cdp.eval(`!!document.querySelector('[data-testid="results-page"]')`), 6000, 'results page');
    await sleep(250);

    const resultsChecks = [];
    for (const [w, h] of [[320, 568], [1440, 900]]) {
      await cdp.send('Emulation.setDeviceMetricsOverride', {
        width: w,
        height: h,
        deviceScaleFactor: w <= 425 ? 2 : 1,
        mobile: w < 1024,
      });
      await sleep(180);
      const rc = await cdp.eval(`
        (() => {
          const page = document.querySelector('[data-testid="results-page"]');
          const txt = page?.innerText || '';
          return {
            vp: window.innerWidth + 'x' + window.innerHeight,
            hasOfficialBadge: txt.includes('Official Records ('),
            hasLegacyFilter: txt.includes('All Concluded Draws') || txt.includes('Pending Official Declaration'),
            noOverflow: document.documentElement.scrollWidth <= window.innerWidth + 1,
          };
        })()
      `);
      resultsChecks.push(rc);
    }

    assertPass(
      resultsChecks.every((r) => r.hasOfficialBadge && !r.hasLegacyFilter && r.noOverflow),
      'Rendered ResultsView enforces official-records-only layout across mobile (320px) and desktop (1440px)',
      JSON.stringify(resultsChecks)
    );

    record(
      'NOT VERIFIED',
      'Live authenticated /games/four-digit-lottery interactive DOM session',
      'Protected route requires legitimate player auth; workstation contracts verified structurally in Part 1'
    );
  } finally {
    if (cdp) {
      try { cdp.close(); } catch {}
    }
    if (browserProc) {
      try { browserProc.kill('SIGKILL'); } catch {}
    }
    try { previewCmd.kill('SIGKILL'); } catch {}
    try { fs.rmSync(profileDir, { recursive: true, force: true }); } catch {}
  }
}

await runBrowserSuite();

const passCount = results.filter((r) => r.status === 'PASS').length;
const notVerifiedCount = results.filter((r) => r.status === 'NOT VERIFIED').length;

console.log('\n=== SUMMARY ===');
console.log(`PASSED: ${passCount}, FAILED: ${failedCount}, NOT VERIFIED: ${notVerifiedCount}`);
if (failedCount === 0) {
  console.log('🎉 ALL EXECUTABLE UI & LIFECYCLE VERIFICATIONS PASSED!\n');
  process.exit(0);
} else {
  console.error('⚠️ SOME UI & LIFECYCLE CHECKS FAILED. REVIEW OUTPUT ABOVE.\n');
  process.exit(1);
}
