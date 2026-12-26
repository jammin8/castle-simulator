#!/bin/zsh
cd "${0:A:h:h}"
for c in $(pgrep -f '^claude '); do
  [[ "$(lsof -a -d cwd -Fn -p $c 2>/dev/null | sed -n 's/^n//p')" = "$PWD"* ]] || continue
  for k in $(pgrep -P $c); do
    case "$(ps -p $k -o command=)" in *server-pdf*|*desktop-commander*|*mcpbridge*) pkill -P $k; kill $k;; esac
  done
done 2>/dev/null
sysctl -n vm.swapusage
