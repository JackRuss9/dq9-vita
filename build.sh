#!/usr/bin/env bash
# Builds the VPK from your own European ROM:
#
#   ./build.sh /path/to/dq9.nds [livearea folder]
#
# Needs VitaSDK (VITASDK set), git, cmake, make, python3 and PyYAML. The first
# run takes 30 to 60 minutes; the next ones only build what changed.
#
# The livearea folder is optional: your own bubble pictures (icon0.png,
# bg.png, startup.png and template.xml).
set -euo pipefail
rom=$(realpath "${1:?Usage: ./build.sh /path/to/dq9.nds [livearea folder]}")
live=${2:+$(realpath "$2")}
: "${VITASDK:?Set VITASDK to the VitaSDK installation}"
export PATH="$VITASDK/bin:$PATH"
cd "$(dirname "$0")"
ROOT=$PWD
export JOBS=${JOBS:-$(nproc)}
python3 -c 'import yaml' 2>/dev/null || { echo "PyYAML is missing: sudo apt install python3-yaml" >&2; exit 1; }

bash deps.sh

# DQIX Enhanced at the version this port was made for, with the patches in
# the order of patches/series.
URL=https://github.com/sackchief/dqix-enhanced.git
COMMIT=65fe2b5b2693741044d84fe27a731dcd510936de
SRC=$ROOT/dqix-enhanced
want=$(cd patches && { echo "$COMMIT"; cat series; while read -r p; do cat "$p"; done < series; } | sha256sum)
[[ -d $SRC/.git ]] || git clone -q "$URL" "$SRC"
if [[ "$(cat "$SRC/.git/dq9-vita" 2>/dev/null || true)" != "$want" ]]; then
  echo "== Applying the Vita patches"
  git -C "$SRC" checkout -q --force "$COMMIT"
  git -C "$SRC" clean -q -fd            # build/ is ignored by its .gitignore, so it stays
  while read -r p; do git -C "$SRC" apply --whitespace=nowarn "$ROOT/patches/$p"; done < patches/series
  echo "$want" > "$SRC/.git/dq9-vita"
fi

VITA_GL_PREFIX=$ROOT/deps/prefix LIVEAREA=$live bash "$SRC/vita/build.sh" "$rom"
mkdir -p out
cp "$(ls -t "$SRC"/build/dq9-vita-*.vpk | head -1)" out/dq9-vita.vpk
echo "== Built out/dq9-vita.vpk (it holds the game's code: keep it to yourself)"
