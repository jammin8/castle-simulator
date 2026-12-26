#!/bin/zsh
[ $# = 0 ] && set -- --everything --strict
"${0:A:h}/keep.sh" 1>&2
exec /usr/bin/python3 "${0:A:h}/app.py" /tmp --check "$@"
