#!/bin/zsh
# Builds the archive and the update feed for a GitHub release.
# With a Developer ID identity the app is notarized, otherwise it is signed ad hoc
# or with the certificate named in NOOKSI_SIGNING_IDENTITY.
set -euo pipefail

script_directory="${0:A:h}"
project_directory="${script_directory:h}"
source "${script_directory}/update-channel.sh"
info_plist="${project_directory}/Nooksi/Info.plist"
release_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${info_plist}")"
build_number="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "${info_plist}")"
build_directory="$(mktemp -d /tmp/nooksi-release.XXXXXX)"
output_directory="${project_directory}/dist"
built_app="${build_directory}/Build/Products/Release/Nooksi.app"
archive_name="Nooksi-${release_version}-macOS.zip"
temporary_archive="${build_directory}/${archive_name}"
output_archive="${output_directory}/${archive_name}"
signing_identity="${NOOKSI_SIGNING_IDENTITY:-}"
development_team="${NOOKSI_TEAM_ID:-}"
notary_profile="${NOOKSI_NOTARY_PROFILE:-nooksi-notary}"

cleanup() {
    rm -rf "${build_directory}"
}
trap cleanup EXIT

finish() {
    "${script_directory}/generate-appcast.sh" "${release_version}"
    print ""
    print "Fertig. Lege auf GitHub das Release v${release_version} an und hänge beide Dateien an:"
    print "  ${output_archive}"
    print "  ${output_directory}/appcast.xml"
    print "  ${repository_url}/releases/new?tag=v${release_version}"
}

if [[ "${sparkle_feed_url}" != https://* || -z "${sparkle_public_key}" ]]; then
    print -u2 "Der Update-Schlüssel fehlt. Richte ihn einmalig ein mit: ./scripts/setup-updates.sh"
    exit 1
fi

# Sparkle compares the build number, not the version. Without a higher one nobody gets the update.
last_tag="$(git -C "${project_directory}" describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)"
if [[ -n "${last_tag}" ]] && git -C "${project_directory}" show "${last_tag}:Nooksi/Info.plist" > "${build_directory}/last.plist" 2>/dev/null; then
    last_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "${build_directory}/last.plist")"
    if (( build_number <= last_build )); then
        print -u2 "CFBundleVersion ist ${build_number}, ${last_tag} hatte schon ${last_build}. Erhöhe in Nooksi/Info.plist beide Versionsnummern."
        exit 1
    fi
fi

if [[ "${signing_identity}" != "Developer ID Application"* ]]; then
    print "nooksi ${release_version} (${build_number}) wird ohne Notarisierung gebaut …"
    SPARKLE_FEED_URL="${sparkle_feed_url}" SPARKLE_PUBLIC_ED_KEY="${sparkle_public_key}" \
        NOOKSI_SIGNING_IDENTITY="${signing_identity:--}" NOOKSI_ARCHS="arm64 x86_64" \
        "${script_directory}/build-app.sh" "${build_directory}" release
    mkdir -p "${output_directory}"
    rm -f "${output_archive}"
    ditto -c -k --sequesterRsrc --keepParent "${build_directory}/nooksi.app" "${output_archive}"
    finish
    exit 0
fi

if [[ ! -d /Applications/Xcode.app/Contents/Developer ]]; then
    print -u2 "Xcode wurde unter /Applications/Xcode.app nicht gefunden."
    exit 1
fi

if [[ -z "${development_team}" ]]; then
    print -u2 "NOOKSI_TEAM_ID muss für ein notarisiertes Release gesetzt sein."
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

finish
