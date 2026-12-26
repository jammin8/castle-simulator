#!/bin/zsh
if [[ -z "$VESPER_OLD" && " $* " != *" --check "* && " $* " == *(Citadel|Valley).swift* ]]; then
  print -u2 "app.sh: refused. These sources hold the old castle or valley, which are closed (rule 208). Build on Build/Join34/Sources; read Build/LIVE.md."
  exit 65
fi
"${0:A:h}/keep.sh" 1>&2
exec /usr/bin/python3 "${0:A:h}/app.py" "$@"
