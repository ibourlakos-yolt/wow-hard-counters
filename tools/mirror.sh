#!/usr/bin/env bash
# Copy this checkout (and the sibling ../LibGranaryDB) to WSL's own disk, then run a command in the copy.
# Called by tools\_wsl.ps1 (and each pack's), with the checkout root as the working directory:
#   bash tools/mirror.sh <subfolder, "." for the root> "<command>"
# Why: busted reads hundreds of files per spec, and files under /mnt/c come through the Windows file bridge: a
# typical spec took 15-20 s there against about 1 s on WSL's disk (measured 2026-12-03).
# The copy is one-way. Edit, commit and play from the Windows checkout; anything changed under /tmp/hc-mirror is
# overwritten by the next run. Layout: /tmp/hc-mirror/<checkout folder>/ beside /tmp/hc-mirror/LibGranaryDB/, as
# the folders sit in HardCountersSuite, so ../LibGranaryDB and the packs' ../../ resolve as they do on Windows.
# WSL empties /tmp at every start (systemd-tmpfiles), so the first run after a start copies everything (about 5 s);
# later runs copy only what changed (about 1 s).
# The same file is in HardCounters and LibGranaryDB; change both.
set -euo pipefail
sub="${1:?usage: bash tools/mirror.sh <subfolder> <command>}"
cmd="${2:?usage: bash tools/mirror.sh <subfolder> <command>}"
src="$PWD"
suite="$(dirname "$src")"
name="$(basename "$src")"
root=/tmp/hc-mirror
mkdir -p "$root"

# $1 = source folder on /mnt/c, $2 = folder name under $root. The lock keeps two runs from copying into one folder.
mirror() {
  (
    flock 9
    rsync -rlt --delete \
      --exclude=/.git --exclude=/SavedVariables --exclude=/dist --exclude=/.luarocks \
      "$1/" "$root/$2/"
  ) 9>"$root/$2.lock"
}

mirror "$src" "$name"
if [ "$name" != "LibGranaryDB" ]; then
  if [ -d "$suite/LibGranaryDB" ]; then
    mirror "$suite/LibGranaryDB" LibGranaryDB
  else
    # no sibling: the library-copy test must be pending, not run against an old copy
    ( flock 9; rm -rf "$root/LibGranaryDB" ) 9>"$root/LibGranaryDB.lock"
  fi
fi

cd "$root/$name/$sub"
exec bash -lc "$cmd"
