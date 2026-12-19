#!/usr/bin/env python3
"""StreamWizard Minecraft servers.

    ./mc new [name]     make a server: pick the Paper version and plugins
    ./mc list           all servers, their address and state

`./mc new --help` shows flags to skip the questions, for example:
    ./mc new coen --version 26.4.1 --plugin challenge:random-letter-blocks \
        --plugin modrinth:viaversion --ops Jochemwhite_ --ram 5G --cpus 2 --asleep --yes
"""
import argparse, hashlib, json, os, re, subprocess, sys, urllib.parse, urllib.request

ROOT = os.path.dirname(os.path.realpath(__file__))  # works through a link in ~/.local/bin
DOMAIN = os.environ.get("MC_DOMAIN", "mc-node-1.streamwizard.org")
CHALLENGES_REPO = "streamwizard/minecraft-challenges"
UA = {"User-Agent": "streamwizard/mc-servers-cli"}
LOADERS = ["paper", "spigot", "bukkit", "purpur"]
POPULAR = [  # Modrinth slugs offered in the picker
    ("viaversion", "newer clients can join"),
    ("viabackwards", "older clients can join"),
    ("luckperms", "permissions and ranks"),
    ("spark", "find lag"),
    ("chunky", "pre-generate the world"),
    ("worldedit", "edit big areas"),
    ("essentialsx", "homes, warps, /tpa and more"),
]

B, DIM, GREEN, YELLOW, RED, PURPLE, END = (
    ("\033[1m", "\033[2m", "\033[32m", "\033[33m", "\033[31m", "\033[38;2;158;122;255m", "\033[0m")
    if sys.stdout.isatty() else ("",) * 7)


# --- HTTP -------------------------------------------------------------------------------

def get_json(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=20) as r:
        return json.load(r)

def download(url, dest, sha512=None, sha256=None):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=120) as r:
        data = r.read()
    if sha512 and hashlib.sha512(data).hexdigest() != sha512:
        raise SystemExit(f"{RED}Checksum mismatch for {url}{END}")
    if sha256 and hashlib.sha256(data).hexdigest() != sha256:
        raise SystemExit(f"{RED}Checksum mismatch for {url}{END}")
    with open(dest, "wb") as f:
        f.write(data)


# --- Sources ----------------------------------------------------------------------------

def paper_versions(limit=8):
    """Supported Paper versions, newest first, with the channel of their latest build."""
    out = []
    for v in get_json("https://fill.papermc.io/v3/projects/paper/versions")["versions"]:
        vid = v["version"]["id"]
        if v["version"]["support"]["status"] != "SUPPORTED":
            continue
        try:
            build = get_json(f"https://fill.papermc.io/v3/projects/paper/versions/{vid}/builds/latest")
            out.append((vid, build["channel"].lower(), build["id"]))
        except Exception:
            continue
        if len(out) >= limit:
            break
    return out

def challenges():
    """Latest release jar of each StreamWizard challenge."""
    seen, out = set(), []
    for rel in get_json(f"https://api.github.com/repos/{CHALLENGES_REPO}/releases?per_page=100"):
        if rel["draft"] or "/" not in rel["tag_name"]:
            continue
        slug, version = rel["tag_name"].split("/", 1)
        jar = next((a for a in rel["assets"] if a["name"].endswith(".jar")), None)
        if slug in seen or not jar:
            continue
        seen.add(slug)
        title = re.sub(r"\s+v?" + re.escape(version.lstrip("v")) + r"$", "", rel["name"] or slug)
        out.append({"kind": "challenge", "id": slug, "title": title,
                    "version": version + (" (pre-release)" if rel["prerelease"] else ""),
                    "file": jar["name"], "url": jar["browser_download_url"],
                    "sha256": (jar.get("digest") or "").removeprefix("sha256:") or None})
    return out

def modrinth_pick(project, mc_version):
    """Newest plugin version for this Minecraft version: release first, else beta/alpha."""
    q = urllib.parse.urlencode({"loaders": json.dumps(LOADERS), "game_versions": json.dumps([mc_version])})
    try:
        versions = get_json(f"https://api.modrinth.com/v2/project/{project}/version?{q}")
    except Exception:
        return None
    for wanted in ("release", "beta", "alpha"):
        for v in versions:
            if v["version_type"] == wanted:
                f = next((f for f in v["files"] if f["primary"]), v["files"][0])
                return {"kind": "modrinth", "id": project, "project_id": v["project_id"],
                        "version": v["version_number"] + ("" if wanted == "release" else f" ({wanted})"),
                        "file": f["filename"], "url": f["url"], "sha512": f["hashes"].get("sha512"),
                        "deps": [d["project_id"] for d in v["dependencies"]
                                 if d["dependency_type"] == "required" and d.get("project_id")]}
    return None

def modrinth_search(query, mc_version, limit=8):
    facets = json.dumps([["project_type:plugin"], [f"versions:{mc_version}"],
                         [f"categories:{l}" for l in LOADERS]])
    q = urllib.parse.urlencode({"query": query, "facets": facets, "limit": limit})
    return [(h["slug"], h["title"], h["description"]) for h in get_json(f"https://api.modrinth.com/v2/search?{q}")["hits"]]

def modrinth_title(project_id):
    try:
        return get_json(f"https://api.modrinth.com/v2/project/{project_id}")["slug"]
    except Exception:
        return project_id


# --- Prompts ----------------------------------------------------------------------------

def ask(question, default=None):
    hint = f" {DIM}[{default}]{END}" if default not in (None, "") else ""
    try:
        answer = input(f"{B}{question}{END}{hint}: ").strip()
    except EOFError:  # input ended (Ctrl+D or a pipe): stop, don't take the defaults
        raise SystemExit("\nStopped, nothing made.")
    return answer or (default or "")

def yes(question, default=True):
    a = ask(question + (" (Y/n)" if default else " (y/N)")).lower()
    return default if not a else a.startswith("y")

def server_dirs():
    for name in sorted(os.listdir(ROOT)):
        d = os.path.join(ROOT, name)
        if name in ("templates", "router", "backups") or not os.path.isdir(d):
            continue
        if any(os.path.exists(os.path.join(d, f)) for f in ("compose.yaml", "docker-compose.yml")):
            yield name, d

def env_file(path):
    out = {}
    if os.path.exists(path):
        for line in open(path):
            m = re.match(r"^([A-Z_]+)=(.*)$", line.strip())
            if m:
                out[m.group(1)] = m.group(2)
    return out

def set_env(path, key, value):
    lines = open(path).read().splitlines()
    for i, line in enumerate(lines):
        if line.startswith(key + "="):
            lines[i] = f"{key}={value}"
            break
    else:
        lines.append(f"{key}={value}")
    open(path, "w").write("\n".join(lines) + "\n")


def run(cmd, **kw):
    """Run quietly; show the output only when it fails."""
    r = subprocess.run(cmd, capture_output=True, text=True, **kw)
    if r.returncode:
        print(r.stdout + r.stderr)
        raise SystemExit(f"{RED}Failed: {' '.join(cmd)}{END}")


# --- Commands ---------------------------------------------------------------------------

def cmd_list(_):
    states = {}
    ps = subprocess.run(["docker", "ps", "-a", "--format", "{{.Label \"com.docker.compose.project\"}}\t{{.State}}"],
                        capture_output=True, text=True).stdout
    for line in ps.splitlines():
        project, _, state = line.partition("\t")
        states[project] = state
    rows = []
    for name, d in server_dirs():
        env = env_file(os.path.join(d, ".env"))
        state = states.get(name, "not created")
        word = {"running": "on", "exited": "asleep", "created": "asleep"}.get(state, state)
        state = (GREEN if word == "on" else DIM) + f"{word:<12}" + END
        plugins = [p for p in os.listdir(os.path.join(d, "plugins"))] if os.path.isdir(os.path.join(d, "plugins")) else []
        plugins = [re.sub(r"[-_]?\d[\w.+-]*\.jar$|\.jar$", "", p) for p in plugins if p.endswith(".jar")]
        limits = f"{env.get('RAM', '?')} {env.get('CPUS', '?')}cpu"
        rows.append((name, env.get("HOST", "-"), state, env.get("MC_VERSION", "26.4.1"), limits, ", ".join(plugins) or "-"))
    if not rows:
        print("No servers yet. Make one with ./mc new")
        return
    w = max(len(r[1]) for r in rows)
    for name, host, state, version, limits, plugins in rows:
        print(f"{B}{name:<16}{END} {host:<{w}}  {state} {version:<8} {limits:<9} {DIM}{plugins}{END}")

def cmd_new(a):
    print(f"\n{PURPLE}{B}StreamWizard{END} {DIM}·{END} new Minecraft server\n")

    # Name
    name = a.name
    while True:
        if not name:
            name = ask("Name (becomes <name>." + DOMAIN + ")")
        if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,30}", name or ""):
            print(f"{RED}Use lowercase letters, digits and dashes.{END}")
        elif os.path.exists(os.path.join(ROOT, name)):
            print(f"{RED}./{name} already exists.{END}")
        else:
            break
        if a.yes:
            sys.exit(1)
        name = None

    # Paper version
    version = a.version
    if not version and a.yes:
        version = paper_versions(1)[0][0]
    if not version:
        print(f"\n{B}Paper version{END} {DIM}(loading...){END}")
        versions = paper_versions()
        for i, (vid, channel, build) in enumerate(versions, 1):
            tag = "" if channel == "stable" else f" {YELLOW}{channel}{END}"
            print(f"  {i}. {vid}{tag} {DIM}build {build}{END}")
        pick = ask("Pick a number", "1")
        version = versions[int(pick) - 1][0] if pick.isdigit() and 0 < int(pick) <= len(versions) else pick

    # Plugins
    chosen = {}
    def add(p):
        chosen[(p["kind"], p["id"])] = p

    for spec in a.plugin or []:
        kind, _, pid = spec.partition(":")
        if kind == "challenge":
            p = next((c for c in challenges() if c["id"] == pid), None)
        elif kind == "modrinth":
            p = modrinth_pick(pid, version)
        else:
            raise SystemExit(f"Plugin must be challenge:<slug> or modrinth:<slug>, not {spec}")
        if not p:
            raise SystemExit(f"{RED}{spec} has no version for Minecraft {version}{END}")
        add(p)

    if not a.yes and a.plugin is None:
        print(f"\n{B}Plugins{END} {DIM}(loading...){END}")
        options = challenges()
        for slug, why in POPULAR:
            p = modrinth_pick(slug, version)
            options.append(p | {"why": why} if p else {"kind": "modrinth", "id": slug, "why": why, "missing": True})
        while True:
            print(f"\n  {DIM}StreamWizard challenges{END}")
            for i, p in enumerate(options, 1):
                if p["kind"] == "modrinth" and (i == 1 or options[i - 2]["kind"] != "modrinth"):
                    print(f"  {DIM}Modrinth{END}")
                mark = f"{GREEN}[x]{END}" if (p["kind"], p["id"]) in chosen else "[ ]"
                label = p.get("title", p["id"]) if p["kind"] == "challenge" else p["id"]
                if p.get("missing"):
                    print(f"  {DIM}{i:>2}. [-] {label}: no version for {version}{END}")
                else:
                    extra = p.get("why", "")
                    print(f"  {i:>2}. {mark} {label} {DIM}{p['version']}{'  ' + extra if extra else ''}{END}")
            a_ = ask(f"\nNumbers to toggle (1 3 5), {B}s <words>{END} to search Modrinth, Enter when done")
            if not a_:
                break
            if a_.startswith("s "):
                hits = modrinth_search(a_[2:], version)
                if not hits:
                    print(f"{YELLOW}Nothing found for {version}.{END}")
                for slug, title, desc in hits:
                    if not any(o["id"] == slug for o in options):
                        p = modrinth_pick(slug, version)
                        if p:
                            options.append(p | {"why": desc[:50]})
                continue
            for tok in a_.replace(",", " ").split():
                if tok.isdigit() and 0 < int(tok) <= len(options) and not options[int(tok) - 1].get("missing"):
                    p = options[int(tok) - 1]
                    key = (p["kind"], p["id"])
                    chosen.pop(key) if key in chosen else add(p)

    # Required dependencies of Modrinth plugins
    queue = [p for p in chosen.values() if p["kind"] == "modrinth"]
    have = {p.get("project_id") for p in queue}
    while queue:
        for dep in queue.pop().get("deps", []):
            if dep in have:
                continue
            have.add(dep)
            p = modrinth_pick(dep, version)
            if p:
                p["id"] = modrinth_title(dep)
                p["why"] = "needed by another plugin"
                add(p)
                queue.append(p)
            else:
                print(f"{YELLOW}A required plugin ({dep}) has no version for {version}.{END}")

    # Settings
    ops = a.ops if a.ops is not None else ("" if a.yes else ask("\nOps (Minecraft names, comma separated)", ""))
    ram = a.ram or ("3G" if a.yes else ask("RAM limit (Java gets 75%)", "3G"))
    cpus = a.cpus or ("2" if a.yes else ask("CPU cores (box has 4)", "2"))
    asleep = a.asleep if a.yes or a.asleep else not yes("Start it now?", True)

    # Summary
    print(f"\n{B}{name}{END} at {PURPLE}{name}.{DOMAIN}{END}")
    print(f"  Paper {version}, {ram} RAM, {cpus} CPU, ops: {ops or '-'}, {'asleep until someone joins' if asleep else 'starts now'}")
    for p in chosen.values():
        print(f"  + {p.get('title', p['id']) if p['kind'] == 'challenge' else p['id']} {DIM}{p['version']}{END}")
    if not a.yes and not yes("Make it?", True):
        print("Nothing made.")
        return

    # Build it
    env = os.environ | {"NO_START": "1", "MC_DOMAIN": DOMAIN}
    run([os.path.join(ROOT, "new-server.sh"), name], env=env)
    d = os.path.join(ROOT, name)
    set_env(os.path.join(d, ".env"), "MC_VERSION", version)
    set_env(os.path.join(d, ".env"), "RAM", ram.upper())
    set_env(os.path.join(d, ".env"), "CPUS", cpus)
    if ops:
        set_env(os.path.join(d, ".env"), "OPS", ops.replace(" ", ""))
    for p in chosen.values():
        print(f"  downloading {p['file']}")
        download(p["url"], os.path.join(d, "plugins", p["file"]), p.get("sha512"), p.get("sha256"))
    run(["docker", "compose", "up", "--no-start" if asleep else "-d"], cwd=d)
    print(f"\n{GREEN}Done.{END} Join {B}{name}.{DOMAIN}{END}" +
          (" (wakes up on the first join)" if asleep else " (starting, give it a minute)"))
    print(f"{DIM}Settings: {d}/.env   Plugins: {d}/plugins   Console: cd {d} && docker compose exec mc rcon-cli{END}")


def main():
    ap = argparse.ArgumentParser(prog="mc", description="StreamWizard Minecraft servers")
    sub = ap.add_subparsers(dest="cmd", required=True)
    n = sub.add_parser("new", help="make a server")
    n.add_argument("name", nargs="?")
    n.add_argument("--version", help="Paper version, e.g. 26.4.1")
    n.add_argument("--plugin", action="append", help="challenge:<slug> or modrinth:<slug>, repeatable")
    n.add_argument("--ops", help="Minecraft names, comma separated")
    n.add_argument("--ram", help="RAM limit for the container, e.g. 4G (Java gets 75%%)")
    n.add_argument("--cpus", help="CPU cores, e.g. 2 or 1.5")
    n.add_argument("--asleep", action="store_true", help="don't start it, it wakes on the first join")
    n.add_argument("--yes", action="store_true", help="no questions, use flags and defaults")
    sub.add_parser("list", help="all servers")
    a = ap.parse_args()
    try:
        {"new": cmd_new, "list": cmd_list}[a.cmd](a)
    except KeyboardInterrupt:
        print("\nStopped, nothing more made.")

if __name__ == "__main__":
    main()
