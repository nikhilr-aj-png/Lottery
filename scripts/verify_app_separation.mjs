import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const root = process.cwd();

test('1. User App completely removes Admin Portal imports, routes, flags, and UI links', () => {
  const appTsx = fs.readFileSync(path.join(root, 'src', 'App.tsx'), 'utf8');
  const profileTsx = fs.readFileSync(path.join(root, 'src', 'components', 'ProfileView.tsx'), 'utf8');
  const lotteryCtxTsx = fs.readFileSync(path.join(root, 'src', 'context', 'LotteryContext.tsx'), 'utf8');

  assert.doesNotMatch(appTsx, /AdminPortal|AdminConsole|AdminAuthGate/);
  assert.doesNotMatch(appTsx, /isAdminRoute|isAdminView|switchToAdminConsole|switchToUserLobby|earnflow_view_mode_user/);
  assert.doesNotMatch(appTsx, /#admin|admin=true/);
  assert.match(appTsx, /<LotteryProvider appMode="user">/);
  assert.match(appTsx, /clean === '\/admin' \|\| clean\.startsWith\('\/admin\/'\)/);

  assert.doesNotMatch(profileTsx, /onSwitchToAdmin|Launch Admin Console|Super Admin Console Access/);

  // resolveTabFromUrl must NOT treat /admin as lotteries
  const resolveMatch = lotteryCtxTsx.match(/const resolveTabFromUrl = \(\) => \{[\s\S]*?return 'not-found';\s*\};/);
  assert.ok(resolveMatch, 'resolveTabFromUrl block must exist');
  assert.doesNotMatch(resolveMatch[0], /effectivePath === '\/admin'|effectivePath\.startsWith\('\/admin\/'\)/);

  // Admin operations & secrets/channels disabled when appMode !== 'admin'
  assert.match(lotteryCtxTsx, /appMode\s*=\s*'user'/);
  assert.match(lotteryCtxTsx, /const isAdminApp = appMode === 'admin';/);
  assert.match(lotteryCtxTsx, /if \(!isAdminApp\) return \{ success: false, error: 'Admin operations are disabled in the User App\.' \};/);
  assert.match(lotteryCtxTsx, /if \(!isAdminApp \|\| authLoading \|\| !user\?\.id \|\| !isAdminOrSuper\) return;/);
});

test('2. Standalone Admin App exists, enforces Admin/Super Admin server auth, and isolates User App', () => {
  const adminAppTsx = fs.readFileSync(path.join(root, 'admin', 'src', 'AdminApp.tsx'), 'utf8');
  const adminMainTsx = fs.readFileSync(path.join(root, 'admin', 'src', 'main.tsx'), 'utf8');
  const adminHtml = fs.readFileSync(path.join(root, 'admin', 'index.html'), 'utf8');
  const adminRobots = fs.readFileSync(path.join(root, 'admin', 'public', 'robots.txt'), 'utf8');
  const adminPortalTsx = fs.readFileSync(path.join(root, 'admin', 'src', 'console', 'AdminPortal.tsx'), 'utf8');
  const adminGateTsx = fs.readFileSync(path.join(root, 'admin', 'src', 'console', 'AdminAuthGate.tsx'), 'utf8');
  const adminConsoleTsx = fs.readFileSync(path.join(root, 'admin', 'src', 'console', 'AdminConsole.tsx'), 'utf8');
  assert.ok(!fs.existsSync(path.join(root, 'src', 'admin')), 'src/admin must not exist in User App source tree');
  const viteAdmin = fs.readFileSync(path.join(root, 'vite.admin.config.ts'), 'utf8');
  const vercelAdmin = fs.readFileSync(path.join(root, 'vercel.admin.json'), 'utf8');

  assert.match(adminAppTsx, /<LotteryProvider appMode="admin">/);
  assert.match(adminAppTsx, /<AdminPortal \/>/);
  assert.match(adminMainTsx, /AdminApp/);
  assert.match(adminHtml, /noindex, nofollow/);
  assert.match(adminRobots, /Disallow: \//);

  // Server-side authorization checks in AdminPortal & AdminAuthGate
  assert.match(adminPortalTsx, /supabase\.rpc\('is_admin'\)/);
  assert.match(adminPortalTsx, /supabase\.rpc\('is_super_admin'\)/);
  assert.match(adminPortalTsx, /403 Forbidden/);
  assert.doesNotMatch(adminPortalTsx, /onSwitchToUserLobby/);

  assert.match(adminGateTsx, /supabase\.rpc\('is_admin'\)/);
  assert.match(adminGateTsx, /supabase\.rpc\('is_super_admin'\)/);
  assert.match(adminGateTsx, /await logout\(\)/);

  // AdminConsole no longer has internal User Lobby route switching
  assert.doesNotMatch(adminConsoleTsx, /onSwitchToUserLobby|earnflow_view_mode_user/);
  assert.match(adminConsoleTsx, /if \(!isSuperAdmin\)/);

  // Independent Vite & Vercel build configs
  assert.match(viteAdmin, /dist-admin/);
  assert.match(vercelAdmin, /dist-admin/);
  assert.match(vercelAdmin, /noindex, nofollow/);
});

test('3. Database migration 20261218 restricts role mutation and profile deletion to Super Admins', () => {
  const mig20261218 = fs.readFileSync(
    path.join(root, 'supabase', 'migrations', '20261218_harden_admin_role_boundaries.sql'),
    'utf8'
  );
  assert.match(mig20261218, /NEW\.role IS DISTINCT FROM OLD\.role AND NOT public\.is_super_admin\(\)/);
  assert.match(mig20261218, /CREATE POLICY "profiles_delete_policy"[\s\S]*private\.is_super_admin\(\)/);
});

test('4. Built User App (dist/) and Admin App (dist-admin/) bundles remain strictly isolated', () => {
  const userDistDir = path.join(root, 'dist', 'assets');
  const adminDistDir = path.join(root, 'dist-admin', 'assets');
  if (!fs.existsSync(userDistDir) || !fs.existsSync(adminDistDir)) {
    return;
  }

  const userJs = fs
    .readdirSync(userDistDir)
    .filter((f) => f.endsWith('.js'))
    .map((f) => fs.readFileSync(path.join(userDistDir, f), 'utf8'))
    .join('\n');

  const adminJs = fs
    .readdirSync(adminDistDir)
    .filter((f) => f.endsWith('.js'))
    .map((f) => fs.readFileSync(path.join(adminDistDir, f), 'utf8'))
    .join('\n');

  // User App bundle must never include Admin Console / Admin Auth Gate strings
  assert.ok(!userJs.includes('EarnFlow Admin Console'), 'User bundle leaked Admin Console title');
  assert.ok(!userJs.includes('Verifying server-side Admin authorization'), 'User bundle leaked AdminPortal');
  assert.ok(!userJs.includes('GamesManagementSuperHub'), 'User bundle leaked GamesManagementSuperHub');

  // Admin App bundle must include Admin Console and must NOT include User CasinoLobby / WalletView
  assert.ok(adminJs.includes('EarnFlow Admin Console'), 'Admin bundle missing AdminAuthGate');
  assert.ok(!adminJs.includes('USDT — TRON (TRC-20)'), 'Admin bundle should not contain User WalletView');
  assert.ok(!fs.existsSync(path.join(root, 'dist-admin', 'CNAME')), 'Admin dist must not copy User CNAME');
  assert.ok(!fs.existsSync(path.join(root, 'dist-admin', 'sitemap.xml')), 'Admin dist must not copy User sitemap.xml');
});
