# Dynast.io Ecosystem — Shared Integration Contracts (API v1)

This document defines the canonical cross-repository contracts shared across all 10 `SimussRSG/*` repositories.

## 1. Unified Feature IDs (`EditionGuard` & `License API`)
- **Free tier (`edition: "free"`):**
  `vps.basic`, `deploy.basic`, `bot.free`, `mods.free`, `macros.single`, `stats.basic`, `logs.view`, `backup.manual`
- **Premium tier (`edition: "premium"`):**
  All Free features plus: `vps.unlimited`, `config.studio`, `bot.pro`, `mods.pro`, `badges.manage`, `roles.manage`, `macros.unlimited`, `stats.webhooks`, `backup.scheduled`, `proxy.badge`

## 2. Service Ports & HTTP/WS Contracts

| Service | Default Port | Health Endpoint | Key Endpoints |
|---|---|---|---|
| `dynastio-license-api` | `3100` | `GET /health` | `POST /api/v1/licenses`, `POST /api/v1/licenses/activate`, `POST /api/v1/licenses/verify`, `POST /api/v1/licenses/revoke`, `GET /api/v1/registry/modules`, `GET /api/v1/audit` |
| `dynastio-player-stats` | `3101` | `GET /health` | `GET /api/v1/stats/current`, `GET /api/v1/stats/leaderboard`, `GET /api/v1/stats/history`, `POST /api/v1/stats/poll` |
| `dynastio-automation` | `3102` | `GET /health` | `GET/POST /api/v1/macros`, `DELETE /api/v1/macros/:id`, `POST /api/v1/server-state/render`, `POST /api/v1/events/player-join` |
| `dynastio-badge-proxy` | `8090` | `GET /health` | `WS /ws` (Bearer token auth; events: `badge_grant`, `badge_revoke`, `role_assign`, `role_revoke`, `sync_request`) |

## 3. `server_state` Template Variables
`{label}`, `{online}`, `{max_players}`, `{time}`, `{date}`, `{uptime}`, `{top_player}`

## 4. `dynctl` CLI JSON Contract (`API v1`)
- Every command supports `--json` -> single JSON object on `stdout`, progress logs on `stderr`.
- Success: `{"ok": true, ...}` (exit `0`). Failure: `{"ok": false, "error": "..."}` (exit `!= 0`).
- `dynctl module list|status|install|update|remove <id> [--json]`

## 5. Mods Catalog Contract (`catalog.json`)
```json
{
  "schema_version": 1,
  "edition": "free",
  "mods": [
    {
      "id": "welcome-banner",
      "name": "Welcome Banner",
      "version": "1.0.0",
      "category": "utility",
      "description": "Greets joining players",
      "file": "mods/welcome-banner.rhai",
      "sha256": "...",
      "min_server_version": "1.4.0",
      "dependencies": []
    }
  ]
}
```
