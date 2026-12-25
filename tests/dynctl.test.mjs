import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';
import { execFileSync, spawn, spawnSync } from 'node:child_process';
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
  const probe = spawnSync('bash', ['--version'], { stdio: 'ignore' });
  return probe.status === 0 ? 'bash' : null;
}

const BASH_BIN = findBash();

function toBashPath(p) {
  if (process.platform !== 'win32') return p;
  return p.replace(/^([A-Za-z]):\\/, (_, d) => `/${d.toLowerCase()}/`).replace(/\\/g, '/');
}

function collectShellFiles() {
  const files = [
    path.join(ROOT, 'bin', 'dynctl'),
    path.join(ROOT, 'install.sh'),
  ];
  for (const dir of ['lib', 'modules']) {
    const fullDir = path.join(ROOT, dir);
    for (const entry of fs.readdirSync(fullDir)) {
      if (entry.endsWith('.sh')) {
        files.push(path.join(fullDir, entry));
      }
    }
  }
  return files;
}

const EXPECTED_MODULES = [
  { id: 'backup', edition: 'free', repo: 'SimussRSG/dynastio-autoinstaller' },
  { id: 'license-api', edition: 'free', repo: 'SimussRSG/dynastio-license-api' },
  { id: 'global-chat', edition: 'free', repo: 'SimussRSG/dynastio-mods-free' },
  { id: 'mods-free', edition: 'free', repo: 'SimussRSG/dynastio-mods-free' },
  { id: 'mods-pro', edition: 'premium', repo: 'SimussRSG/dynastio-mods-pro' },
  { id: 'player-stats', edition: 'free', repo: 'SimussRSG/dynastio-player-stats' },
  { id: 'automation', edition: 'free', repo: 'SimussRSG/dynastio-automation' },
  { id: 'badge-proxy', edition: 'premium', repo: 'SimussRSG/dynastio-badge-proxy' },
  { id: 'discord-bot-free', edition: 'free', repo: 'SimussRSG/dynastio-discord-bot-free' },
  { id: 'discord-bot-pro', edition: 'premium', repo: 'SimussRSG/dynastio-discord-bot-pro' },
];

test('all shell scripts and bin/dynctl use LF line endings and valid bash shebangs', () => {
  const files = collectShellFiles();
  assert.ok(files.length >= 15, `expected >= 15 shell files, got ${files.length}`);
  for (const file of files) {
    const rel = path.relative(ROOT, file);
    const content = fs.readFileSync(file, 'utf8');
    assert.equal(content.includes('\r\n'), false, `${rel} must use LF line endings`);
    assert.ok(content.startsWith('#!/usr/bin/env bash\n'), `${rel} must start with #!/usr/bin/env bash`);
  }
});

test('all shell scripts and bin/dynctl pass bash -n syntax check', { skip: !BASH_BIN }, () => {
  for (const file of collectShellFiles()) {
    const rel = path.relative(ROOT, file);
    const res = spawnSync(BASH_BIN, ['-n', file], { encoding: 'utf8' });
    assert.equal(res.status, 0, `bash -n failed for ${rel}: ${res.stderr}`);
  }
});

test('lib/common.sh defines DYNCTL_VERSION matching package.json and verify_pro_license()', () => {
  const pkg = JSON.parse(fs.readFileSync(path.join(ROOT, 'package.json'), 'utf8'));
  const common = fs.readFileSync(path.join(ROOT, 'lib', 'common.sh'), 'utf8');
  assert.match(common, new RegExp(`^DYNCTL_VERSION="${pkg.version.replace(/\./g, '\\.')}"$`, 'm'));
  assert.match(common, /^verify_pro_license\(\)/m);
  assert.match(common, /\/api\/v1\/licenses\/verify/);
});

test('docs/ECOSYSTEM-CONTRACTS.md exists and documents API v1 contracts', () => {
  const docPath = path.join(ROOT, 'docs', 'ECOSYSTEM-CONTRACTS.md');
  assert.equal(fs.existsSync(docPath), true, 'docs/ECOSYSTEM-CONTRACTS.md must exist');
  const content = fs.readFileSync(docPath, 'utf8');
  assert.match(content, /Unified Feature IDs/);
  assert.match(content, /\/api\/v1\/licenses\/verify/);
});

test('modules/registry.json conforms to schema and includes all 9 ecosystem modules', () => {
  const regPath = path.join(ROOT, 'modules', 'registry.json');
  const reg = JSON.parse(fs.readFileSync(regPath, 'utf8'));
  assert.equal(reg.schema_version, 1);
  assert.ok(Array.isArray(reg.modules));
  assert.equal(reg.modules.length, EXPECTED_MODULES.length);

  for (const expected of EXPECTED_MODULES) {
    const entry = reg.modules.find((m) => m.id === expected.id);
    assert.ok(entry, `Missing module '${expected.id}' in registry.json`);
    assert.equal(entry.edition, expected.edition);
    assert.equal(entry.repo, expected.repo);
    assert.equal(typeof entry.name, 'string');
    assert.ok(entry.name.length > 0);
    assert.equal(typeof entry.version, 'string');
    assert.match(entry.version, /^\d+\.\d+\.\d+$/);
    assert.equal(typeof entry.description, 'string');
    assert.ok(entry.description.length > 0);
    assert.ok(Array.isArray(entry.dependencies), `${expected.id} dependencies must be an array`);
  }
});

test('every registry module has modules/<id>.sh with 4 lifecycle functions and pro license checks', () => {
  const reg = JSON.parse(fs.readFileSync(path.join(ROOT, 'modules', 'registry.json'), 'utf8'));
  for (const mod of reg.modules) {
    const scriptPath = path.join(ROOT, 'modules', `${mod.id}.sh`);
    assert.equal(fs.existsSync(scriptPath), true, `Missing module script: modules/${mod.id}.sh`);
    const src = fs.readFileSync(scriptPath, 'utf8');
    for (const fn of ['module_status', 'module_install', 'module_update', 'module_remove']) {
      assert.match(src, new RegExp(`^${fn}\\(\\)`, 'm'), `modules/${mod.id}.sh must define ${fn}()`);
    }
    if (mod.edition === 'premium') {
      assert.match(src, /verify_pro_license/, `Premium module modules/${mod.id}.sh must call verify_pro_license`);
    }
  }
});

test('load_env_file safely parses unquoted values with spaces and heal helpers exist', { skip: !BASH_BIN }, () => {
  const healPath = path.join(ROOT, 'lib', '00-heal.sh');
  assert.equal(fs.existsSync(healPath), true, 'lib/00-heal.sh must exist');
  const healSrc = fs.readFileSync(healPath, 'utf8');
  for (const fn of ['wait_apt_lock', 'heal_apt', 'heal_env_files', 'heal_ufw', 'heal_fail2ban', 'heal_docker', 'heal_nginx', 'heal_tls', 'heal_data_sqlite', 'heal_server_json', 'heal_from_log', 'cmd_heal']) {
    assert.match(healSrc, new RegExp(`^${fn}\\(\\)`, 'm'), `lib/00-heal.sh must define ${fn}()`);
  }

  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'dynctl-env-'));
  const badEnv = path.join(tmpDir, 'server-api.env');
  fs.writeFileSync(badEnv, 'DYNASTIO_LABEL=Simuss Server\nDYNASTIO_PIN_CODE=364-624-976\n', 'utf8');
  try {
    const out = execFileSync(
      BASH_BIN,
      ['-c', `source "${toBashPath(path.join(ROOT, 'lib', 'common.sh'))}"; load_env_file "${toBashPath(badEnv)}"; printf '%s|%s' "$DYNASTIO_LABEL" "$DYNASTIO_PIN_CODE"`],
      { encoding: 'utf8' }
    );
    assert.equal(out, 'Simuss Server|364-624-976');
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});

test('dynctl CLI version, help, capabilities, module list & status work via bash', { skip: !BASH_BIN }, () => {
  const dynctlPath = path.join(ROOT, 'bin', 'dynctl');
  const tmpState = fs.mkdtempSync(path.join(os.tmpdir(), 'dynctl-state-'));
  const env = {
    ...process.env,
    MODULES_STATE_DIR: tmpState,
    STACKS_ROOT: path.join(tmpState, 'stacks'),
  };

  try {
    const pkg = JSON.parse(fs.readFileSync(path.join(ROOT, 'package.json'), 'utf8'));
    // version --json
    const verOut = execFileSync(BASH_BIN, [dynctlPath, 'version', '--json'], { encoding: 'utf8', env });
    const verJson = JSON.parse(verOut);
    assert.equal(verJson.ok, true);
    assert.equal(verJson.version, pkg.version);
    assert.equal(verJson.api_version, 1);

    // help
    const helpOut = execFileSync(BASH_BIN, [dynctlPath, 'help'], { encoding: 'utf8', env });
    assert.match(helpOut, /module list/);
    assert.match(helpOut, /capabilities/);

    // capabilities --json
    const capOut = execFileSync(BASH_BIN, [dynctlPath, 'capabilities', '--json'], { encoding: 'utf8', env });
    const capJson = JSON.parse(capOut);
    assert.equal(capJson.ok, true);
    assert.equal(capJson.dynctl_version, pkg.version);
    assert.equal(capJson.modules.length, EXPECTED_MODULES.length);

    // module list --json
    const listOut = execFileSync(BASH_BIN, [dynctlPath, 'module', 'list', '--json'], { encoding: 'utf8', env });
    const listJson = JSON.parse(listOut);
    assert.equal(listJson.ok, true);
    assert.equal(listJson.modules.length, EXPECTED_MODULES.length);
    const proMod = listJson.modules.find((m) => m.id === 'mods-pro');
    assert.equal(proMod.edition, 'premium');
    assert.equal(proMod.installed, false);

    // module status --json for free & premium modules
    for (const id of ['backup', 'license-api', 'mods-pro', 'badge-proxy', 'discord-bot-pro']) {
      const stOut = execFileSync(BASH_BIN, [dynctlPath, 'module', 'status', id, '--json'], { encoding: 'utf8', env });
      const stJson = JSON.parse(stOut);
      assert.equal(stJson.ok, true);
      assert.equal(stJson.module, id);
      assert.equal(stJson.installed, false);
    }
  } finally {
    fs.rmSync(tmpState, { recursive: true, force: true });
  }
});

function runBashAsync(args, opts = {}) {
  return new Promise((resolve, reject) => {
    const child = spawn(BASH_BIN, args, { ...opts, stdio: ['ignore', 'pipe', 'pipe'] });
    let stdout = '';
    let stderr = '';
    child.stdout.on('data', (d) => { stdout += d.toString(); });
    child.stderr.on('data', (d) => { stderr += d.toString(); });
    child.on('error', reject);
    child.on('close', (status) => resolve({ status, stdout, stderr }));
  });
}

test('verify_pro_license handles missing credentials, valid, and revoked licenses', { skip: !BASH_BIN }, async () => {
  const server = http.createServer((req, res) => {
    if (req.method === 'POST' && req.url === '/api/v1/licenses/verify') {
      let body = '';
      req.on('data', (chunk) => { body += chunk; });
      req.on('end', () => {
        const parsed = JSON.parse(body || '{}');
        res.setHeader('Content-Type', 'application/json');
        if (parsed.key === 'VALID-KEY-123') {
          res.writeHead(200);
          res.end(JSON.stringify({ ok: true, valid: true, status: 'active', feature: parsed.feature }));
        } else {
          res.writeHead(403);
          res.end(JSON.stringify({ ok: false, valid: false, status: 'revoked', error: 'License revoked' }));
        }
      });
      return;
    }
    res.writeHead(404);
    res.end();
  });

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  const baseUrl = `http://127.0.0.1:${port}`;
  const commonBash = toBashPath(path.join(ROOT, 'lib', 'common.sh'));

  try {
    // 1. Missing credentials -> JSON error, non-zero exit
    const missing = await runBashAsync([
      '-c',
      `source "${commonBash}"; JSON_MODE=1; DYNASTIO_LICENSE_ENV="/nonexistent/license.env"; unset LICENSE_API_URL LICENSE_KEY; verify_pro_license "mods.pro"`,
    ]);
    assert.notEqual(missing.status, 0);
    const missingJson = JSON.parse(missing.stdout.trim());
    assert.equal(missingJson.ok, false);
    assert.match(missingJson.error, /LICENSE_API_URL/);

    // 2. Valid license -> exit 0
    const valid = await runBashAsync([
      '-c',
      `source "${commonBash}"; JSON_MODE=1; LICENSE_API_URL="${baseUrl}"; LICENSE_KEY="VALID-KEY-123"; verify_pro_license "mods.pro"`,
    ]);
    assert.equal(valid.status, 0, `expected exit 0, got ${valid.status}: ${valid.stdout} ${valid.stderr}`);

    // 3. Revoked license -> JSON error, non-zero exit
    const revoked = await runBashAsync([
      '-c',
      `source "${commonBash}"; JSON_MODE=1; LICENSE_API_URL="${baseUrl}"; LICENSE_KEY="REVOKED-KEY"; verify_pro_license "mods.pro"`,
    ]);
    assert.notEqual(revoked.status, 0);
    const revokedJson = JSON.parse(revoked.stdout.trim());
    assert.equal(revokedJson.ok, false);
    assert.match(revokedJson.error, /revoked/i);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test('cmd_module_install_generic installs from local git repo and rolls back on failure', { skip: !BASH_BIN }, () => {
  const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'dynctl-mod-test-'));
  const goodRepo = path.join(tmpRoot, 'good-repo');
  const badRepo = path.join(tmpRoot, 'bad-repo');
  const stacksDir = path.join(tmpRoot, 'stacks');
  const stateDir = path.join(tmpRoot, 'state');

  fs.mkdirSync(goodRepo, { recursive: true });
  fs.mkdirSync(badRepo, { recursive: true });

  fs.writeFileSync(path.join(goodRepo, 'install.sh'), '#!/usr/bin/env bash\necho "installed ok"\n');
  fs.writeFileSync(path.join(badRepo, 'install.sh'), '#!/usr/bin/env bash\nexit 1\n');

  for (const repoDir of [goodRepo, badRepo]) {
    execFileSync('git', ['init'], { cwd: repoDir, stdio: 'ignore' });
    execFileSync('git', ['config', 'user.email', 'test@dynast.io'], { cwd: repoDir, stdio: 'ignore' });
    execFileSync('git', ['config', 'user.name', 'Test'], { cwd: repoDir, stdio: 'ignore' });
    execFileSync('git', ['add', '.'], { cwd: repoDir, stdio: 'ignore' });
    execFileSync('git', ['commit', '-m', 'init'], { cwd: repoDir, stdio: 'ignore' });
  }

  const commonBash = toBashPath(path.join(ROOT, 'lib', 'common.sh'));
  const modsBash = toBashPath(path.join(ROOT, 'lib', '04-modules.sh'));
  const stacksBash = toBashPath(stacksDir);
  const stateBash = toBashPath(stateDir);
  const goodRepoBash = toBashPath(goodRepo);
  const badRepoBash = toBashPath(badRepo);

  try {
    // 1. Successful install
    const okRes = spawnSync(
      BASH_BIN,
      [
        '-c',
        `source "${commonBash}"; source "${modsBash}"; require_root() { :; }; STACKS_ROOT="${stacksBash}"; MODULES_STATE_DIR="${stateBash}"; JSON_MODE=1; cmd_module_install_generic "good-mod" "${goodRepoBash}" "free"`,
      ],
      { encoding: 'utf8' }
    );
    assert.equal(okRes.status, 0, `expected install success, got stderr=${okRes.stderr} stdout=${okRes.stdout}`);
    const okJson = JSON.parse(okRes.stdout.trim());
    assert.equal(okJson.ok, true);
    assert.equal(okJson.module, 'good-mod');
    assert.equal(fs.existsSync(path.join(stateDir, 'good-mod.installed')), true);
    assert.equal(fs.existsSync(path.join(stacksDir, 'good-mod', 'install.sh')), true);

    // 2. Failed install.sh -> automatic rollback removes partial clone & state file
    const failRes = spawnSync(
      BASH_BIN,
      [
        '-c',
        `source "${commonBash}"; source "${modsBash}"; require_root() { :; }; STACKS_ROOT="${stacksBash}"; MODULES_STATE_DIR="${stateBash}"; JSON_MODE=1; cmd_module_install_generic "bad-mod" "${badRepoBash}" "free"`,
      ],
      { encoding: 'utf8' }
    );
    assert.notEqual(failRes.status, 0);
    const failJson = JSON.parse(failRes.stdout.trim());
    assert.equal(failJson.ok, false);
    assert.match(failJson.error, /rolled back/i);
    assert.equal(fs.existsSync(path.join(stacksDir, 'bad-mod')), false, 'partial clone must be removed on rollback');
    assert.equal(fs.existsSync(path.join(stateDir, 'bad-mod.installed')), false, 'state file must not exist after rollback');
  } finally {
    fs.rmSync(tmpRoot, { recursive: true, force: true });
  }
});
