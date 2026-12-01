#!/bin/sh
# Builds ProfitCraft's release zip from a tag, with both addon folders side by side at the zip's root (WowUp installs
# both): ProfitCraft/ (the repo without plan/ and the other export-ignore files, see .gitattributes) and
# ProfitCraft_History/ (the price history's companion, its own folder in the repo).
#   plan/tools/build-zip.sh <version> [output folder]   (tag v<version> must exist; run from the repo root)
# Writes ProfitCraft-<version>-forever.zip into the output folder (default: the current one) and prints its path.
set -eu
version="$1"
dir="${2:-$(pwd)}"
tag="v$version"
out="$dir/ProfitCraft-$version-forever.zip"
tmp=$(mktemp -d)
git archive --format=tar --prefix=ProfitCraft/ "$tag" -- . ':(exclude)ProfitCraft_History' | tar -x -C "$tmp"
git archive --format=tar "$tag" ProfitCraft_History | tar -x -C "$tmp"
rm -f "$out"
(cd "$tmp" && zip -qr "$out" ProfitCraft ProfitCraft_History)
rm -rf "$tmp"
echo "$out"
