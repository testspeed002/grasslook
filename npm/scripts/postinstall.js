#!/usr/bin/env node

const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');
const os = require('os');

function installIntoDirectory(bundledArchive, destDir) {
  fs.mkdirSync(destDir, { recursive: true });
  const stagingDir = fs.mkdtempSync(path.join(destDir, '.grasslook-install-'));
  const targetApp = path.join(destDir, 'Grasslook.app');
  const extractedApp = path.join(stagingDir, 'Grasslook.app');
  const backupApp = path.join(stagingDir, 'Grasslook.app.backup');
  let movedExistingToBackup = false;

  try {
    execFileSync('tar', ['-xzf', bundledArchive, '-C', stagingDir]);

    if (!fs.existsSync(extractedApp)) {
      throw new Error(`Archive ${bundledArchive} did not contain Grasslook.app`);
    }

    if (fs.existsSync(targetApp)) {
      fs.renameSync(targetApp, backupApp);
      movedExistingToBackup = true;
    }

    try {
      fs.renameSync(extractedApp, targetApp);
    } catch (swapErr) {
      if (movedExistingToBackup && fs.existsSync(backupApp) && !fs.existsSync(targetApp)) {
        try {
          fs.renameSync(backupApp, targetApp);
        } catch (_) {}
      }
      throw swapErr;
    }

    return targetApp;
  } finally {
    try {
      fs.rmSync(stagingDir, { recursive: true, force: true });
    } catch (_) {}
  }
}

function installApp() {
  if (process.platform !== 'darwin') {
    console.warn('⚠️  Grasslook is designed specifically for macOS (Sonoma / Sequoia).');
    return null;
  }

  const bundledArchive = path.join(__dirname, '../app/Grasslook.app.tar.gz');
  if (!fs.existsSync(bundledArchive)) {
    console.log('ℹ️  Pre-bundled archive not present in npm tarball.');
    console.log('    Grasslook will launch using your locally built or installed application.');
    return null;
  }

  const destinations = ['/Applications', path.join(os.homedir(), '.grasslook')];
  let lastError = null;

  for (const destDir of destinations) {
    try {
      if (destDir === '/Applications') {
        console.log('==> Installing Grasslook into /Applications...');
      }
      const installedApp = installIntoDirectory(bundledArchive, destDir);
      console.log(`🌱 Grasslook installed successfully to ${installedApp}`);
      return installedApp;
    } catch (err) {
      lastError = err;
      if (destDir === '/Applications') {
        console.log('==> Standard /Applications write failed, installing to ~/.grasslook/ ...');
      }
    }
  }

  throw lastError;
}

module.exports = { installApp };

if (require.main === module) {
  installApp();
}
