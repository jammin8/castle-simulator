#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
Tools/Form/keep.mac.sh build "${1:-curtain,towers}" 6 | cut -c1-260
Build/Form/venv/bin/python Tools/Form/keep.walk.py Build/Form/try/keepmac/keep-near | grep -v "^clear .* $" | cut -c1-420
