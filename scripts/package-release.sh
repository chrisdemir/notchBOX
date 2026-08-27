#!/bin/zsh
set -euo pipefail

script_directory="${0:A:h}"
project_directory="${script_directory:h}"
info_plist="${project_directory}/NotchBox/Info.plist"
release_version="${1:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${info_plist}")}"
build_directory="$(mktemp -d /tmp/notchbox-release.XXXXXX)"
output_directory="${project_directory}/dist"
built_app="${build_directory}/Build/Products/Release/NotchBox.app"
archive_name="NotchBox-${release_version}-macOS.zip"
temporary_archive="${build_directory}/${archive_name}"
output_archive="${output_directory}/${archive_name}"

cleanup() {
    rm -rf "${build_directory}"
}
trap cleanup EXIT

if [[ ! -d /Applications/Xcode.app/Contents/Developer ]]; then
    print -u2 "Xcode wurde unter /Applications/Xcode.app nicht gefunden."
    exit 1
fi

export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

print "Notch Box ${release_version} wird als Universal Release gebaut …"
xcodebuild \
    -project "${project_directory}/NotchBox.xcodeproj" \
    -scheme NotchBox \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "${build_directory}" \
    ARCHS='arm64 x86_64' \
    ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_IDENTITY=- \
    DEVELOPMENT_TEAM= \
    build

codesign --verify --deep --strict --verbose=2 "${built_app}"

mkdir -p "${output_directory}"
ditto -c -k --sequesterRsrc --keepParent "${built_app}" "${temporary_archive}"
mv -f "${temporary_archive}" "${output_archive}"

print ""
print "Release-Paket erstellt: ${output_archive}"
