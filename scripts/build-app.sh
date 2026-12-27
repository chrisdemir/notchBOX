#!/bin/zsh
# Builds nooksi.app from the Swift package: build-app.sh <output directory> [release|debug]
# Works with the Command Line Tools alone.
# SPARKLE_FEED_URL and SPARKLE_PUBLIC_ED_KEY switch on the updater, NOOKSI_ARCHS="arm64 x86_64"
# makes a Universal app; package-release.sh sets all three.
set -euo pipefail

script_directory="${0:A:h}"
project_directory="${script_directory:h}"
output_directory="${1:?Zielordner fehlt}"
configuration="${2:-release}"
# Build products stay out of iCloud Drive.
scratch="${NOOKSI_BUILD_DIRECTORY:-${HOME}/Library/Caches/nooksi-build}"
app="${output_directory}/nooksi.app"
resources="${app}/Contents/Resources"

if ! xcrun --find swift >/dev/null 2>&1; then
    if [[ -d /Library/Developer/CommandLineTools ]]; then
        export DEVELOPER_DIR=/Library/Developer/CommandLineTools
    else
        print -u2 "Es fehlen die Apple-Entwicklerwerkzeuge. Installiere sie mit: xcode-select --install"
        exit 1
    fi
fi

# A certificate gives nooksi a lasting identity, so macOS keeps its permissions
# across updates. Without one the app is signed ad hoc.
identity="${NOOKSI_SIGNING_IDENTITY:-}"
if [[ -z "${identity}" ]]; then
    identity="$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID Application/ { print $2; exit }')"
fi
[[ -n "${identity}" ]] || identity="-"

arch_options=()
for arch in ${=NOOKSI_ARCHS:-}; do arch_options+=(--arch "${arch}"); done

swift build --package-path "${project_directory}" --scratch-path "${scratch}" -c "${configuration}" "${arch_options[@]}" --product Nooksi \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks
products="$(swift build --package-path "${project_directory}" --scratch-path "${scratch}" -c "${configuration}" "${arch_options[@]}" --show-bin-path)"

rm -rf "${app}"
mkdir -p "${app}/Contents/MacOS" "${app}/Contents/Frameworks" "${resources}"
cp "${products}/Nooksi" "${app}/Contents/MacOS/Nooksi"
ditto "${products}/Sparkle.framework" "${app}/Contents/Frameworks/Sparkle.framework"
ditto "${project_directory}/Nooksi/Resources/de.lproj" "${resources}/de.lproj"
ditto "${project_directory}/Nooksi/Resources/en.lproj" "${resources}/en.lproj"
cp "${project_directory}/Nooksi/Resources/media-bridge.pl" "${resources}/"

iconset="$(mktemp -d)/AppIcon.iconset"
mkdir -p "${iconset}"
cp "${project_directory}"/Nooksi/Assets.xcassets/AppIcon.appiconset/*.png "${iconset}/"
iconutil -c icns "${iconset}" -o "${resources}/AppIcon.icns"
rm -rf "${iconset:h}"

plist="${app}/Contents/Info.plist"
sed -e 's/\$(EXECUTABLE_NAME)/Nooksi/' -e 's/\$(PRODUCT_NAME)/nooksi/' \
    -e 's/\$(PRODUCT_BUNDLE_IDENTIFIER)/com.chrisdemir.Nooksi/' -e 's/\$(MACOSX_DEPLOYMENT_TARGET)/26.0/' \
    -e "s|\$(SPARKLE_FEED_URL)|${SPARKLE_FEED_URL:-}|" -e "s|\$(SPARKLE_PUBLIC_ED_KEY)|${SPARKLE_PUBLIC_ED_KEY:-}|" \
    "${project_directory}/Nooksi/Info.plist" > "${plist}"
/usr/libexec/PlistBuddy -c 'Add :CFBundleIconFile string AppIcon' "${plist}"
print -n 'APPL????' > "${app}/Contents/PkgInfo"

"${project_directory}/MediaBridge/build.sh" "${resources}" "${identity}"
xattr -cr "${app}"
codesign --force --deep --sign "${identity}" "${app}/Contents/Frameworks/Sparkle.framework"
codesign --force --sign "${identity}" --entitlements "${project_directory}/Nooksi/Nooksi.entitlements" "${app}"
codesign --verify --deep --strict "${app}"

if [[ "${identity}" == "-" ]]; then
    print "Hinweis: ohne Zertifikat signiert. macOS kann nach dem nächsten Update erneut nach Freigaben fragen."
fi
print "Gebaut: ${app}"
