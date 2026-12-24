# Changelog

Все заметные изменения в **dynastio-autoinstaller** (`dynctl`) фиксируются в этом файле.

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
