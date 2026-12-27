#!/bin/bash
# Supply a local checkout of jqssun/android-titanium-extension.
# Only its committed sources are needed. No CRX or signing key is used.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
upstream=${1:?Pass the path to an upstream extension checkout}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git -C "$upstream" archive HEAD src | tar -x -C "$work"
git -C "$work" apply "$root"/extensions/patches/0001-*.patch
node "$root/tests/download-retry.test.cjs" "$work/src"
