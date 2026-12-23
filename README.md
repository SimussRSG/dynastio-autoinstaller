# dynctl — Dynast.io Ecosystem CLI Auto-Installer (v0.2.0)

Модульный CLI-автоустановщик и менеджер VPS-узлов для экосистемы серверов **Dynast.io**.
Максимально прост и для ручного использования (интерактивное меню по `dynctl`), и для подключения к отдельному **GUI-центру управления по SSH** (единый `--json` контракт на всех командах, карточка подключения `dynctl node-card`, управление SSH-ключами).

## Быстрый старт на VPS
```bash
git clone https://github.com/SimussRSG/dynastio-autoinstaller.git /opt/stacks/dynastio-autoinstaller
sudo bash /opt/stacks/dynastio-autoinstaller/install.sh
```

## Использование человеком (в SSH)
Просто запусти **`dynctl`** без аргументов — откроется интерактивное меню (статус, 12-точечная проверка, логи, рестарт, бэкап, конфиг, карточка для GUI, обновление).

Или напрямую командами:
```bash
dynctl status                                          # Сводка по VPS и серверу
dynctl verify                                          # 12 проверок здоровья
dynctl config show                                     # Текущие настройки сервера
dynctl config set --label "MyServer" --max-players 50 --apply
dynctl server logs 80                                  # Последние 80 строк лога
dynctl server restart                                  # Перезапуск контейнера
dynctl module list                                     # Модули экосистемы
dynctl module install backup                           # Горячий бэкап SQLite + settings
dynctl node-card                                       # JSON-карточка для вставки в GUI-центр
dynctl self-update                                     # Обновление dynctl из GitHub
```

## Подключение к GUI-центру (API v1)
Подробный контракт описан в [docs/GUI-CONTRACT.md](docs/GUI-CONTRACT.md).
- Каждая команда поддерживает `--json` и возвращает валидный JSON в `stdout` (а ошибки в `{"ok":false,"error":"..."}`).
- `dynctl capabilities --json` — автообнаружение версии API, команд и модулей.
- `dynctl node-card --json` — готовая карточка подключения узла.
- `dynctl ssh-key add "<pubkey>" --json` — привязка SSH-ключа GUI-центра без ручного редактирования `authorized_keys`.
