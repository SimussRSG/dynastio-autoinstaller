# dynctl — Dynast.io Ecosystem CLI Auto-Installer

Модульный CLI-автоустановщик и менеджер VPS-узлов для экосистемы серверов **Dynast.io**.
Работает как интерактивно в SSH-консоли, так и в machine-readable режиме (`--json`, `--yes`, `--config`) для управления из отдельного GUI-приложения по SSH.

## Возможности (v0.1.0)
- **`base install`** — идемпотентная подготовка Ubuntu VPS: Docker CE, Swap 2 ГБ (`swappiness=10`), таймзона `Europe/Moscow`, UFW (`22/80/443`), Fail2ban, Nginx, Certbot, `gh`, `jq`, `sqlite3`, ротация логов journald и Docker, структура `/opt/stacks`, `/etc/stacks`, `/var/lib/stacks`.
- **`server install`** — деплой `n0uk/dynast.io-server-private:release`, выпуск Let's Encrypt TLS, генерация защищённого Nginx (`/cmd` и `/mods` закрыты `403`, `tcp_nodelay on`, отдельный WebSocket upstream под будущий proxy), настройка `server.json` (`ip`, `ssl_host`, `label`, `announcement_time: 15`) и `/etc/dynastio/server-api.env` (`0600`).
- **`status` / `verify`** — полная диагностика узла и 12-точечная проверка здоровья (с поддержкой `--json` для GUI).
- **`module`** — реестр плагинов (`modules/registry.json`) с рабочим модулем `backup` и зарезервированными слотами под `proxy`, `discord-bot`, `player-stats`, `mods`.

## Установка на VPS
```bash
git clone https://github.com/SimussRSG/dynastio-autoinstaller.git /opt/stacks/dynastio-autoinstaller
sudo bash /opt/stacks/dynastio-autoinstaller/install.sh
```

## Использование
```bash
# Диагностика и проверка
dynctl status
dynctl status --json
dynctl verify
dynctl verify --json

# Полная настройка нового VPS по конфигу (без интерактива)
cp /opt/stacks/dynastio-autoinstaller/install.env.example /etc/dynastio/install.env
nano /etc/dynastio/install.env
dynctl --config /etc/dynastio/install.env --yes base install
dynctl --config /etc/dynastio/install.env --yes server install

# Управление сервером
dynctl server restart
dynctl server logs 100
dynctl server nginx

# Модули
dynctl module list
dynctl module list --json
dynctl module install backup

# Самообновление из GitHub
dynctl self-update
```

## Контракт для GUI (SSH + `--json`)
Все команды диагностики поддерживают флаг `--json`:
- `dynctl status --json` -> JSON с блоками `system`, `services`, `server`, `modules`.
- `dynctl verify --json` -> `{"ok": true|false, "passed": N, "total": 12, "checks": [...]}` (код возврата `0` или `1`).
- `dynctl module list --json` -> `{"modules": [...]}`.
- `dynctl module install backup --json` -> `{"ok": true, "module": "backup", "archive": "..."}`.
