#!/bin/zsh
set -euo pipefail

script_directory="${0:A:h}"
project_directory="${script_directory:h}"
build_directory="$(mktemp -d /tmp/notchbox-install.XXXXXX)"
applications_directory="${HOME}/Applications"
installed_app="${applications_directory}/Notch Box.app"
built_app="${build_directory}/Build/Products/Release/NotchBox.app"

if [[ ! -d /Applications/Xcode.app/Contents/Developer ]]; then
    print -u2 "Xcode wurde unter /Applications/Xcode.app nicht gefunden."
    exit 1
fi

export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

print "Notch Box wird als Release-App gebaut …"
xcodebuild \
    -project "${project_directory}/NotchBox.xcodeproj" \
    -scheme NotchBox \
    -configuration Release \
    -destination 'platform=macOS' \
    -derivedDataPath "${build_directory}" \
    build

mkdir -p "${applications_directory}"

# Avoid LaunchServices reusing a still-running Xcode debug instance with the
# same bundle identifier when the installed app is opened below.
pkill -x NotchBox 2>/dev/null || true

if [[ -d "${installed_app}" ]]; then
    timestamp="$(date +%Y%m%d-%H%M%S)"
    backup_directory="${project_directory}/.build/previous-installations"
    backup_app="${backup_directory}/Notch Box.previous-${timestamp}.backup"
    mkdir -p "${backup_directory}"
    print "Die bisherige Installation wird gesichert: ${backup_app}"
    mv "${installed_app}" "${backup_app}"
fi

ditto "${built_app}" "${installed_app}"
open -n "${installed_app}"

print ""
print "Installiert: ${installed_app}"
print "Ab jetzt kannst du Notch Box über Spotlight oder Finder starten."
