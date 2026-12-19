# StreamWizard Minecraft servers

Independent Paper servers on one box, all on port 25565. Players connect to
`<name>.mc-node-1.streamwizard.org` and mc-router sends them to the right server.

```
coen.mc-node-1.streamwizard.org ─┐
test.mc-node-1.streamwizard.org ─┼─> box:25565 ─> mc-router ─> <name>-mc-1 container
```

On the box this folder is `/opt/mc-servers`.

## New server

```bash
./mc new          # asks for a name, Paper version, plugins, ops, RAM and CPU
./mc list         # all servers, their address and if they're on or asleep
```

Plugins come from StreamWizard challenge releases on GitHub and from Modrinth (a short list,
or `s <words>` to search). Only versions that work with the chosen Minecraft version are
offered, and required plugins (like ViaVersion for ViaBackwards) are added for you.
Without questions: `./mc new --help`.

Use `mc` from any folder (once per user, then log in again):

```bash
mkdir -p ~/.local/bin && ln -sf /opt/mc-servers/mc ~/.local/bin/mc
```

`mc` uses `new-server.sh` underneath, which also works on its own:

```bash
./new-server.sh coen
```

Copies `templates/paper` to `./coen` (fresh world), sets its address in `coen/.env` and starts it.
Change settings in `coen/.env`, then `cd coen && docker compose up -d`.
`NO_START=1 ./new-server.sh coen` makes it asleep: it starts on the first join.

## Sleeping servers

Servers stop by themselves after 10 minutes without players and start again when someone
joins (about 20-40 seconds, the login waits). The server list shows "server is asleep"
meanwhile. Only busy servers use RAM.

- Always on for one server: `mc-router.auto-scale-down: "false"` in its `compose.yaml`.
- Other idle time for all: `AUTO_SCALE_DOWN_AFTER=30m` in `router/.env`, then
  `docker compose -f router/compose.yaml up -d`.

## Day to day

| What | Command |
|---|---|
| Console | `cd coen && docker compose exec mc rcon-cli` |
| Logs | `cd coen && docker compose logs -f mc` |
| Stop / start | `cd coen && docker compose stop` / `docker compose up -d` |
| Remove from the router | `./new-server.sh --remove coen` (removes the container, keeps folder and world) |
| Router logs | `docker compose -f router/compose.yaml logs -f` |

## How it fits together

- `router/` mc-router, the only thing with an open port. It finds servers by their
  `mc-router.host` label (from `HOST` in each server's `.env`) and sends the real player IP
  to Paper with the PROXY protocol.
- The router reaches Docker only through `socket-proxy`, which allows list, start and stop.
  The router faces the internet, so it never gets the real Docker socket.
- `templates/paper/` the server template: StreamWizard MOTD and icon, no published port,
  joins the `mc-servers` network, PROXY protocol on.
- DNS: `*.mc-node-1.streamwizard.org` A record to the box, Cloudflare **DNS only** (grey cloud).
  The orange cloud can't carry Minecraft.
- Servers stay in online mode: mc-router only passes the connection on, Mojang login still
  happens on each server.
- A server can't be reached without the router: Paper expects the PROXY header.

## Changes

Work on a branch and open a pull request; the **Check** workflow must pass. Then on the box:

```bash
cd /opt/mc-servers && git pull
```

Secrets only ever go in `.env` files on the box, never in this repo. MIT license.
