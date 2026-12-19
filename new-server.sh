#!/usr/bin/env bash
# Make a new Minecraft server from a template.
#
#   ./new-server.sh <name> [template]     # template defaults to paper
#   ./new-server.sh --remove <name>       # remove the container (keeps the folder and world)
#
# Creates ./<name> with a fresh world, reachable at <name>.$MC_DOMAIN through mc-router.
# Starts it unless NO_START=1. After that mc-router stops it when empty and starts it on join.
set -euo pipefail
cd "$(dirname "$0")"
MC_DOMAIN=${MC_DOMAIN:-mc-node-1.streamwizard.org}

if [[ ${1:-} == --remove ]]; then
  name=${2:?usage: $0 --remove <name>}
  (cd "$name" && docker compose down)
  echo "Removed the $name container, so $name.$MC_DOMAIN is gone. ./$name is still there."
  exit 0
fi

name=${1:?usage: $0 <name> [template]}
template=templates/${2:-paper}
[[ $name =~ ^[a-z0-9][a-z0-9-]{0,30}$ ]] || { echo "Name: lowercase letters, digits and dashes" >&2; exit 1; }
[[ -d $template ]] || { echo "No template $template" >&2; exit 1; }
[[ -e $name ]] && { echo "./$name already exists" >&2; exit 1; }

# Router first: it owns the mc-servers network
docker compose -f router/compose.yaml up -d

cp -r "$template" "$name"
rm -rf "$name/data" "$name/.env"
mkdir -p "$name/data"
{ printf '# Address players use. mc-router reads it from the container label.\nHOST=%s.%s\n\n' "$name" "$MC_DOMAIN"
  cat "$name/.env.example"; } > "$name/.env"

if [[ ${NO_START:-0} != 1 ]]; then
  (cd "$name" && docker compose up -d)
else
  (cd "$name" && docker compose create)   # router knows it, starts it on first join
fi
echo "Made $name: connect to $name.$MC_DOMAIN. Settings in ./$name/.env, then: cd $name && docker compose up -d"
