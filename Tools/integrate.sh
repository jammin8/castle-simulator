#!/bin/zsh
set -u
cd "${0:A:h:h}"
out=${OUT:-Build/Integration}; from=${FROM:-Sources}; list=${PARTS:-Build/Parts.txt}; export VESPER_FIRST=1
lacking=0
( while kill -0 $$ 2>/dev/null; do touch Build/JOINING; sleep 15; done; rm -f Build/JOINING ) &
beat=$!
trap 'kill $beat 2>/dev/null; rm -f Build/JOINING' EXIT
rm -rf $out/src; mkdir -p $out/src
for f in AudioContract Soundscape Foley Score Army Artillery Atmosphere Battle Beacons Citadel Collapse Combat CommandModel Keys Pick Commander Engines Field Furnishings Gates HUD Highlands Scans Music ScorePlayer ValleyData Interior Sky Storm Understory Valley Volleys Site Flight Air Weather CloudView Siege Stage Crowd Sight Pace EyeDesk ScenePart main "$@"; do cp $from/$f.swift $out/src/; done
grep -q "Bedrock\|bedrock" $out/src/*.swift && [ -f $from/Bedrock.swift ] && cp $from/Bedrock.swift $out/src/
for f in Ways Routes Warmup Groundwork; do [ -f $from/$f.swift ] && cp $from/$f.swift $out/src/; done
parts=()
[ -f $list ] && while read -r name needs; do
  [[ -z "$name" || "$name" = \#* ]] && continue
  ok=1
  for f in ${name}Part ${=needs}; do [ -f $from/$f.swift ] || { echo "part $name lacks $f"; ok=0; lacking=1; }; done
  [ $ok = 1 ] || continue
  parts+=($name)
  for f in ${name}Part ${=needs}; do [ -f $out/src/$f.swift ] || cp $from/$f.swift $out/src/; done
done < $list
[ $lacking = 1 ] && [ -z "${LACKS_OK:-}" ] && { echo "NOT BUILT: a part lacks a file (LACKS_OK=1 builds without it)"; exit 3; }
[ -f Build/Held.txt ] && while read -r f why; do
  [ -f $out/src/$f.swift ] && [ -f Build/Good/$f.swift ] && cp Build/Good/$f.swift $out/src/$f.swift && echo "held back $f: $why"
done < Build/Held.txt
catalog() {
  { echo 'enum PartCatalog {'; echo '    static let all: [(name: String, type: ScenePart.Type)] = ['
    for n in $parts; do echo "        (\"$n\", ${n}Part.self),"; done
    echo '    ]'; echo '}'; } > $out/src/PartCatalog.swift
}
catalog
Tools/app.sh $out --from $out/src --ship --name vesper.new > $out/log 2>&1
code=$?
echo "build exit $code"
tail -40 $out/log
if [ $code = 0 ] && [ -z "${FAST:-}" ]; then
  Tools/app.sh $out --from $out/src --ship --whole --name vesper.new > $out/log 2>&1
  code=$?
  tail -40 $out/log
fi
[ $code = 0 ] || exit $code
mv $out/vesper.new $out/vesper
rm -f /tmp/vesper-menu.png /tmp/vesper-play.png
OS_ACTIVITY_DT_MODE=1 LIMIT=260 Tools/render.sh picture Tools/watch.sh 240 $out/sample.txt $out/vesper --smoke ${=VESPER_FLAGS:-} > $out/run.log 2>&1
r=$?
if [ $r = 124 ]; then
  echo "stopped after 240 s"
else
  echo "run exit $r"
  faults=$(grep -cE 'Compiler error while building render pipeline|no pipeline state|failed compiling shader|program_source:.*error:|NOT SOLID' $out/run.log)
  if [ $faults != 0 ]; then echo "SHADER FAULT $faults lines"; grep -E 'Compiler error while building render pipeline|no pipeline state|failed compiling shader|program_source.*error:|NOT SOLID' $out/run.log | cut -c1-300 | sort | uniq -c | sort -rn | head -8; r=70; fi
  if [ -z "${NO_START:-}" ] && grep -q "start FAULT" $out/vesper; then Tools/start.sh $out/vesper || { echo "START FAULT: the game does not start as a player starts it"; r=71; }; elif [ -z "${NO_START:-}" ]; then echo "START NOT TESTED: this build does not know --start"; r=72; fi
  if [ -z "${NO_START:-}" ] && grep -q "is not in full screen" $out/vesper; then FULL=1 Tools/start.sh $out/vesper || { echo "START FAULT: the game does not start in full screen"; r=71; }; fi
  if [ $r = 0 ] && [ $from = Sources ]; then mkdir -p Build/Good; cp $out/src/*.swift Build/Good/; rm -f Build/Good/{main,Field,PartCatalog}.swift; fi
fi
grep -vE 'custom samplers|/metal/__bits/|METAL_FUNC|^ +[\^~]' $out/run.log | cut -c1-300 | tail -20
ls -la /tmp/ | grep vesper- || true
[ $r = 0 ] || { mv $out/vesper $out/vesper.failed; echo "FAILED ($r): kept as $out/vesper.failed"; }
exit $r
