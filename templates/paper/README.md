# StreamWizard Paper server

Template for a Paper server with StreamWizard branding (server icon and MOTD).
Runs in Docker behind mc-router, with [itzg/minecraft-server](https://docker-minecraft-server.readthedocs.io).

## Start

Don't copy this folder by hand: run `../../new-server.sh <name>`. It copies the folder
(fresh world), sets `HOST` in `.env` and starts the server. See `../../README.md`.

| What | Command (inside the server's folder) |
|---|---|
| Console | `docker compose exec mc rcon-cli` |
| Logs | `docker compose logs -f mc` |
| Stop | `docker compose down` |
| Update Paper | `docker compose pull && docker compose up -d` (new builds download on start) |

## What goes where

- `.env` per server settings: address (`HOST`), ops, RAM and CPU limits, MOTD, whitelist
- `compose.yaml` the Paper version (`MC_VERSION`, default 26.4.1) and everything else
- `plugins/` plugin jars, loaded on start
- `config/` seeds Paper's config on first start (PROXY protocol on for mc-router)
- `data/` world, configs, logs (not committed)
- `branding/` logo and `server-icon.png` (64x64)

## Branding

- Icon: `python3 scripts/make-icon.py` rebuilds `branding/server-icon.png` from the logo
  (needs Pillow). Also writes a big `server-icon-preview.png` to check it.
- MOTD: two lines in `.env`, `\n` between them. `§x§9§e§7§a§f§f` is Wizard purple `#9e7aff`.
  Restart to apply.
