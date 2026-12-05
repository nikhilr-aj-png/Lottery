import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const rootDir = path.resolve(__dirname, '..');

function copyDirClean(srcDir, destDir, excludedTopEntries = new Set()) {
  if (!fs.existsSync(path.join(srcDir, 'index.html'))) {
    throw new Error(`Missing built bundle at ${srcDir}. Run Vite build before syncing Android assets.`);
  }

  fs.rmSync(destDir, { recursive: true, force: true });
  fs.mkdirSync(destDir, { recursive: true });

  const copyRecursive = (currentSrc, currentDest, isTopLevel) => {
    const entries = fs.readdirSync(currentSrc, { withFileTypes: true });
    for (const entry of entries) {
      if (isTopLevel && excludedTopEntries.has(entry.name)) {
        continue;
      }
      const srcPath = path.join(currentSrc, entry.name);
      const destPath = path.join(currentDest, entry.name);
      if (entry.isDirectory()) {
        fs.mkdirSync(destPath, { recursive: true });
        copyRecursive(srcPath, destPath, false);
      } else if (entry.isFile()) {
        fs.copyFileSync(srcPath, destPath);
      }
    }
  };

  copyRecursive(srcDir, destDir, true);
}

function readBundleJs(assetsWwwDir) {
  const assetsDir = path.join(assetsWwwDir, 'assets');
  if (!fs.existsSync(assetsDir)) return '';
  return fs
    .readdirSync(assetsDir)
    .filter((file) => file.endsWith('.js'))
    .map((file) => fs.readFileSync(path.join(assetsDir, file), 'utf8'))
    .join('\n');
}

const userDist = path.join(rootDir, 'dist');
const adminDist = path.join(rootDir, 'dist-admin');
const userAssetsWww = path.join(rootDir, 'android-apps', 'app-user', 'src', 'main', 'assets', 'www');
const adminAssetsWww = path.join(rootDir, 'android-apps', 'app-admin', 'src', 'main', 'assets', 'www');

// Exclude large downloadable APK binary & offline SW from User APK assets
copyDirClean(userDist, userAssetsWww, new Set(['download', 'sw.js']));
copyDirClean(adminDist, adminAssetsWww, new Set(['sw.js']));

// Verify strict isolation between User and Admin APK web payloads
const userJs = readBundleJs(userAssetsWww);
const adminJs = readBundleJs(adminAssetsWww);

if (!userJs || !adminJs) {
  throw new Error('Synced Android assets are missing JS bundles.');
}
if (userJs.includes('EarnFlow Admin Console') || userJs.includes('AdminAuthGate')) {
  throw new Error('Isolation check failed: User APK web bundle contains Admin Console strings.');
}
if (fs.existsSync(path.join(userAssetsWww, 'download')) || fs.existsSync(path.join(userAssetsWww, 'sw.js'))) {
  throw new Error('Cleanup check failed: download/ or sw.js leaked into User APK assets.');
}
if (!fs.existsSync(path.join(adminAssetsWww, 'logo.png'))) {
  throw new Error('Admin branding check failed: admin logo.png is missing.');
}

console.log(`Synced User bundle -> ${path.relative(rootDir, userAssetsWww)}`);
console.log(`Synced Admin bundle -> ${path.relative(rootDir, adminAssetsWww)}`);
