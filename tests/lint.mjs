import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, '..');

function findBash() {
  if (process.platform === 'win32') {
    const candidates = [
      'C:\\Program Files\\Git\\bin\\bash.exe',
      'C:\\Program Files\\Git\\usr\\bin\\bash.exe',
      'C:\\Program Files (x86)\\Git\\bin\\bash.exe',
    ];
    for (const c of candidates) {
      if (fs.existsSync(c)) return c;
    }
    return null;
  }
  try {
    execFileSync('bash', ['--version'], { stdio: 'ignore' });
    return 'bash';
  } catch {
    return null;
  }
}

function collectShellFiles() {
  const files = [
    path.join(ROOT, 'bin', 'dynctl'),
    path.join(ROOT, 'install.sh'),
  ];
  for (const dir of ['lib', 'modules']) {
    const fullDir = path.join(ROOT, dir);
    if (!fs.existsSync(fullDir)) continue;
    for (const entry of fs.readdirSync(fullDir)) {
      if (entry.endsWith('.sh')) {
        files.push(path.join(fullDir, entry));
      }
    }
  }
  return files;
}

const errors = [];
const shellFiles = collectShellFiles();
const bashBin = findBash();

for (const file of shellFiles) {
  const rel = path.relative(ROOT, file);
  const content = fs.readFileSync(file, 'utf8');

  if (content.includes('\r\n')) {
    errors.push(`CRLF line endings detected in ${rel}`);
  }
  if (!content.startsWith('#!/usr/bin/env bash\n')) {
    errors.push(`Invalid or missing bash shebang in ${rel}`);
  }
  if (bashBin) {
    try {
      execFileSync(bashBin, ['-n', file], { stdio: 'pipe' });
    } catch (err) {
      errors.push(`bash -n failed for ${rel}: ${err.stderr?.toString() || err.message}`);
    }
  }
}

const registryPath = path.join(ROOT, 'modules', 'registry.json');
try {
  const reg = JSON.parse(fs.readFileSync(registryPath, 'utf8'));
  if (!Array.isArray(reg.modules) || reg.modules.length === 0) {
    errors.push('modules/registry.json must contain a non-empty modules array');
  }
} catch (err) {
  errors.push(`Invalid JSON in modules/registry.json: ${err.message}`);
}

if (errors.length > 0) {
  console.error('Lint failed:');
  for (const e of errors) console.error(`  - ${e}`);
  process.exit(1);
}

console.log(`Lint passed: ${shellFiles.length} shell files verified${bashBin ? ' (including bash -n)' : ''}.`);
