#!/bin/zsh
set -u
cd "${0:A:h:h:h}"
[ $# -ge 1 ] || { echo "usage: Tools/qa/build.sh <build number>   (sanitizers: Tools/qa/build-sanitized.sh)"; exit 64; }
n=$1 home=Build/QA/$1 out=Build/QA/$1/plain
if [ ! -d $home/src ]; then
  [ -d Build/Keep/src-$n ] || { echo "no Build/Keep/src-$n"; exit 1; }
  mkdir -p $home
  cp -Rp Build/Keep/src-$n $home/src
  cp -p Build/Keep/vesper-$n $home/vesper
fi
rm -rf $out/kit; mkdir -p $out/kit
cp $home/src/*.swift $out/kit/; chmod -R u+w $out/kit
sed -e '/^UserDefaults.standard.register/,$d' -e 's|^  static let diary = .*|  static let diary = URL(fileURLWithPath: "'$PWD/$home'/nights-of-the-test.json")|' $home/src/main.swift > $out/kit/Game.swift
if grep -q 'hud = HUD(frame: rect, eye' $home/src/main.swift; then
  { echo 'import Cocoa'; echo 'import SceneKit'; echo 'extension Game {'; echo '  func joined(_ rect: NSRect) {'
    sed -n '/hud = HUD(frame: rect, eye/,/hud.wantsLayer = true/p' $home/src/main.swift
    echo '  }'; echo '}'; } > $out/kit/Joined.swift
fi
for f in ${PROBE:-Tools/qa/probe}/*.swift; do sed '/^@testable import vesper/d' $f > $out/kit/${${f:t}/#main.swift/main.swift}; done
if grep -q 'nights.json' $out/kit/*.swift; then echo "the kit would write the player's own diary; stopped"; exit 1; fi
define=(-D SOUNDSCAPE_TEST)
has() { grep -q "$1" $home/src/main.swift && define+=(-D $2); }
has "crowd.update" CROWD
has "Sight.shared.veil" FOG
has "DirectorPart.live" FILM
has "lazy var pace" PACE
has "floor: field.cameraFloor" FLOOR
has "lazy var keep[: ]" KEEP
has "storm: next.start.storm" STORM
has "var seed = Game.asked" SEED
has "hud = HUD(frame: rect, eye" JOINED
has "muster?.beasts" BEASTS
has "var muster: Muster?" MUSTER
has "var prelude: Prelude?" PRELUDE
has "static let diary" DIARY
[ -f $home/src/Plans.swift ] && define+=(-D CARDS)
has "func furnish(_ curtain: Curtain)" CURTAIN
[ -f $out/kit/Joined.swift ] && define+=(-D FLOOR)
[ -z "${PROBE:-}" ] && [ -f Tools/qa/never/CrowdAudit.txt ] && grep -q 'private func choose(_ slot: Int' $out/kit/Crowd.swift && { cat Tools/qa/never/CrowdAudit.txt >> $out/kit/Crowd.swift; define+=(-D AUDIT); }
Tools/app.sh $out $out/kit/*.swift --with main --name qa --strict $define
code=$?
echo "build $n exit $code"
exit $code
