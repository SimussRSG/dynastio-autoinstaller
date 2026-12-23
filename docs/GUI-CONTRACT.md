# GUI Control Center <-> `dynctl` SSH Contract (API v1)

Отдельное GUI-приложение (Electron / Tauri / Web) управляет любым количеством VPS **без дополнительного агента-демона и без открытых портов** — только по SSH, вызывая `/usr/local/bin/dynctl ... --json`.

## 1. Правила протокола
1. Всегда передавай `--json` (и `--yes` для мутирующих операций).
2. Весь `stdout` — строго один валидный JSON-объект. Логи прогресса идут в `stderr`.
3. При ошибке любой команды `stdout` содержит `{"ok": false, "error": "..."}`, а код возврата `!= 0`.
4. Пароли, `PIN_CODE`, `DYNASTIO_WEB_PASSWORD` и токены **никогда** не возвращаются в JSON-ответах.

## 2. Подключение нового VPS в GUI (за 1 шаг)
На сервере достаточно выполнить:
```bash
dynctl node-card
```
и вставить выданный JSON в GUI. Для беспарольного входа GUI добавляет свой публичный ключ одной командой:
```bash
dynctl ssh-key add "ssh-ed25519 AAAA... dynast-gui-center" --json
```

## 3. Команды для GUI

| Задача в GUI | Команда по SSH | Ключевые поля JSON |
|---|---|---|
| Проверка связи и возможностей | `dynctl capabilities --json` | `ok`, `api_version`, `dynctl_version`, `commands[]`, `modules[]` |
| Карточка узла (Dashboard) | `dynctl status --json` | `system`, `services`, `server`, `modules[]` |
| Индикатор здоровья (12/12) | `dynctl verify --json` | `ok`, `passed`, `total`, `checks[{name,ok,detail}]` |
| Чтение настроек сервера | `dynctl config show --json` | `domain`, `public_ip`, `label`, `max_players`, `announcement_time` |
| Изменение настроек + рестарт | `dynctl config set --label "New" --max-players 50 --apply --json` | `ok`, `applied` |
| Старт / Стоп / Рестарт | `dynctl server restart --json` | `ok`, `action`, `running` |
| Логи сервера | `dynctl server logs 100 --json` | `ok`, `count`, `lines[]` |
| Список модулей | `dynctl module list --json` | `modules[{id,name,status,repo}]` |
| Горячий бэкап | `dynctl module install backup --json` | `ok`, `module`, `archive` |
| Обновление `dynctl` на VPS | `dynctl self-update --json` | `ok`, `commit`, `version` |
