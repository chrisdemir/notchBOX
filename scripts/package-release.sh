#!/bin/zsh
set -euo pipefail

script_directory="${0:A:h}"
project_directory="${script_directory:h}"
info_plist="${project_directory}/Nooksi/Info.plist"
release_version="${1:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${info_plist}")}"
build_directory="$(mktemp -d /tmp/nooksi-release.XXXXXX)"
output_directory="${project_directory}/dist"
built_app="${build_directory}/Build/Products/Release/Nooksi.app"
archive_name="Nooksi-${release_version}-macOS.zip"
temporary_archive="${build_directory}/${archive_name}"
output_archive="${output_directory}/${archive_name}"
signing_identity="${NOOKSI_SIGNING_IDENTITY:-}"
development_team="${NOOKSI_TEAM_ID:-}"
notary_profile="${NOOKSI_NOTARY_PROFILE:-nooksi-notary}"
sparkle_feed_url="${SPARKLE_FEED_URL:-}"
sparkle_public_key="${SPARKLE_PUBLIC_ED_KEY:-}"

cleanup() {
    rm -rf "${build_directory}"
}
trap cleanup EXIT

if [[ ! -d /Applications/Xcode.app/Contents/Developer ]]; then
    print -u2 "Xcode wurde unter /Applications/Xcode.app nicht gefunden."
    exit 1
fi

if [[ -z "${signing_identity}" || -z "${development_team}" ]]; then
    print -u2 "NOOKSI_SIGNING_IDENTITY und NOOKSI_TEAM_ID müssen für ein öffentliches Release gesetzt sein."
    exit 1
fi

if [[ -z "${sparkle_feed_url}" || "${sparkle_feed_url}" != https://* || -z "${sparkle_public_key}" ]]; then
    print -u2 "SPARKLE_FEED_URL (HTTPS) und SPARKLE_PUBLIC_ED_KEY müssen gesetzt sein."
    exit 1
fi

export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

print "nooksi ${release_version} wird als Universal Release gebaut …"
xcodebuild \
    -project "${project_directory}/Nooksi.xcodeproj" \
    -scheme Nooksi \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "${build_directory}" \
    ARCHS='arm64 x86_64' \
    ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="${signing_identity}" \
    DEVELOPMENT_TEAM="${development_team}" \
    OTHER_CODE_SIGN_FLAGS="--timestamp" \
    SPARKLE_FEED_URL="${sparkle_feed_url}" \
    SPARKLE_PUBLIC_ED_KEY="${sparkle_public_key}" \
    build

codesign --verify --deep --strict --verbose=2 "${built_app}"

mkdir -p "${output_directory}"
ditto -c -k --sequesterRsrc --keepParent "${built_app}" "${temporary_archive}"

print "Build wird von Apple notarisiert …"
xcrun notarytool submit "${temporary_archive}" --keychain-profile "${notary_profile}" --wait
xcrun stapler staple "${built_app}"
xcrun stapler validate "${built_app}"
spctl --assess --type execute --verbose=2 "${built_app}"

# The stapled ticket is part of the public artifact, so archive once more after stapling.
rm -f "${temporary_archive}"
ditto -c -k --sequesterRsrc --keepParent "${built_app}" "${temporary_archive}"
mv -f "${temporary_archive}" "${output_archive}"

print ""
print "Release-Paket erstellt: ${output_archive}"
print "Erzeuge anschließend den signierten Appcast mit: ./scripts/generate-appcast.sh"
