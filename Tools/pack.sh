#!/bin/zsh
set -e
[ $# = 2 ] || { echo "usage: Tools/pack.sh <game binary> <target.app>"; exit 64; }
root="${0:A:h:h}"; bin="${1:A}"; app="$2"; new="$app.new"
rm -rf "$new"; mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources/Assets"
cp "$root/Build/App/Info.plist" "$new/Contents/Info.plist"; printf 'APPL????' > "$new/Contents/PkgInfo"
cp "$bin" "$new/Contents/MacOS/Vesper Reach"; cp "$root/Build/App/Vesper.icns" "$new/Contents/Resources/"
for part in Audio Figures Flyers Motion Radiance Scans; do cp -Rc "$root/Assets/$part" "$new/Contents/Resources/Assets/"; done
cp -c "$root"/Assets/Audio/*.wav "$new/Contents/Resources/" 2>/dev/null || true
xattr -cr "$new"; codesign --force --sign - --timestamp=none "$new" 2>&1 | tail -1
codesign --verify --deep --strict "$new"
rm -rf "$app"; mv "$new" "$app"; du -sh "$app"
