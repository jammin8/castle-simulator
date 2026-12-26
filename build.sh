#!/bin/zsh
set -eu
cd "${0:A:h}"
xcodebuild -project Vesper.xcodeproj -scheme Vesper -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath "$PWD/Build" build > build.log
