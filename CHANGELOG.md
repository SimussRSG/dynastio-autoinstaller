# Changelog

Все заметные изменения в **dynastio-autoinstaller** (`dynctl`) фиксируются в этом файле.

## [0.4.0] — 2026-12-25

### Добавлено
- **Автономный движок самодиагностики и автопочинки (`lib/00-heal.sh`, `dynctl heal`):**
  - `wait_apt_lock` + `heal_apt` (ожидание/очистка мёртвых блокировок, `dpkg --configure -a`, `apt-get -f install`, сброс кэша списков).
  - `heal_disk_space` (безопасная очистка кэшей при `< 2 ГБ` на `/`) и `heal_dns` (fallback `1.1.1.1` / `8.8.8.8`).
  - `heal_env_files` (авто-экранирование небезопасных `.env` через `shlex.quote`).
  - `heal_ufw` (автоопределение реальных SSH-портов через `sshd -T` / `$SSH_CONNECTION`, чтобы не отрезать SSH!).
  - `heal_fail2ban` (авто-переключение на `backend = systemd` на Ubuntu 24+/26+).
  - `heal_docker` (валидация/бэкап `daemon.json`, fallback на `docker.io` если `get.docker.com` не поддерживает новую ОС).
  - `heal_port_conflicts` (остановка конфликтующих `apache2`/`caddy`/`lighttpd`), `strip_ipv6_if_needed` (автоматическое удаление `listen [::]` если IPv6 отключён), `heal_nginx` (ACME-fallback при отсутствии сертификатов).
  - `heal_tls` (ожидание DNS, проверка совпадения IP, очистка lock-файлов certbot, fallback `--webroot` → `--standalone`).
  - `heal_data_sqlite` (автопочинка Docker-бага, когда `data.sqlite` стал папкой), `heal_server_json` (бэкап битого JSON + правильный re-seed `settings/.` без вложенных папок), `find_free_local_port` (автосмена порта при занятом `8080`).
  - `heal_from_log` — универсальный анализатор неизвестных ошибок с автозапуском подходящих процедур восстановления.

### Исправлено
- `load_env_file` безопасно читает `.env` даже с неэкранированными пробелами (`Simuss Server`).
- `install.sh` и `dynctl self-update` автоматически восстанавливают повреждённый/изменённый git-репозиторий.
- `01-base.sh`: fallback для swap (`fallocate` → `dd` → мягкое предупреждение на OpenVZ/LXC), опциональный `gh`.
- `03-status.sh`: читает реальный порт из `/etc/dynastio/server-api.env` вместо жёсткого `8080`.

## [0.3.1] — 2026-12-24

### Улучшено
- **Полная копия сервера (`modules/backup.sh`):** теперь `dynctl module install backup` сохраняет не только `data.sqlite` и `settings`, но и `maps/`, `mods/`, `resource-packs/`, `badges.json`, `text_for_proxy.json`, все `.env` из `/etc/dynastio/` и `/etc/stacks/`, а также конфиг Nginx (`/etc/nginx/conf.d/dynastio.conf`).

## [0.3.0] — 2026-12-23

### Добавлено
- Полный реестр всех 9 модулей экосистемы в `modules/registry.json` (`backup`, `license-api`, `mods-free`, `mods-pro`, `player-stats`, `automation`, `badge-proxy`, `discord-bot-free`, `discord-bot-pro`) с разделением на `free` и `premium`.
- Серверная проверка PRO-лицензии (`verify_pro_license()` в `lib/common.sh`) через `POST ${LICENSE_API_URL}/api/v1/licenses/verify`.
- Универсальный установщик git-модулей (`lib/04-modules.sh`) с автоматическим откатом (rollback) при ошибке установки.
- Автоматические тесты (`tests/dynctl.test.mjs`, 9/9 PASS), линтер (`tests/lint.mjs`), документация контрактов `docs/ECOSYSTEM-CONTRACTS.md` и GitHub Actions CI.

### Исправлено
- Добавлен `_dynctl_python()` для корректной работы в Windows Git Bash без сбоя на заглушке `python3`.

## [0.2.0] — 2026-12-23

### Добавлено
- Единый JSON API v1 (`--json`) для всех команд, интерактивное меню при запуске `dynctl` без аргументов, `capabilities`, `node-card`, `config show|set`, `ssh-key list|add|remove`, `docs/GUI-CONTRACT.md`.

## [0.1.0] — 2026-12-23

### Добавлено
- Первый релиз `dynctl`: `base install`, `server install|start|stop|restart|logs|nginx|tls`, `status`, `verify` (12 проверок), `module` и рабочий модуль `backup`.
