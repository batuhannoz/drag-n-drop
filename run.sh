#!/bin/zsh

set -euo pipefail

cd "$(dirname "$0")"

./build.sh release

# Replace a previously running instance so the new build is used.
pkill -x Raf >/dev/null 2>&1 || true
sleep 0.3

open build/Raf.app

echo "Raf başlatıldı. Menü çubuğundaki tepsi simgesine bakabilirsiniz."
