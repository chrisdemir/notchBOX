#!/bin/zsh
# Builds the media helper: build.sh <output directory> [codesign identity]
set -euo pipefail
source_directory="${0:A:h}"
output="$1"
identity="${2:--}"
mkdir -p "${output}"
# arm64e is required: the system perl runs as arm64e on Apple silicon.
xcrun --sdk macosx clang -arch arm64 -arch arm64e -arch x86_64 -mmacosx-version-min=26.0 \
    -Os -fobjc-arc -fvisibility=hidden -dynamiclib -framework Foundation \
    "${source_directory}/NooksiMediaBridge.m" -o "${output}/NooksiMediaBridge.dylib"
sign_options=()
# Notarized releases need a secure timestamp and the hardened runtime.
[[ "${identity}" == "-" ]] || sign_options=(--timestamp --options runtime)
codesign --force --sign "${identity}" "${sign_options[@]}" "${output}/NooksiMediaBridge.dylib"
