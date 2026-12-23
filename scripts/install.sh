#!/bin/zsh
# Builds nooksi and installs it to /Applications. Settings are not touched.
set -euo pipefail

script_directory="${0:A:h}"
installed_app="/Applications/nooksi.app"
backup_directory="${HOME}/Library/Application Support/Nooksi/Backup"
build_directory="$(mktemp -d)"
trap 'rm -rf "${build_directory}"' EXIT

"${script_directory}/build-app.sh" "${build_directory}" release

# Quit the running copy, otherwise macOS would only bring it to the front.
pkill -x Nooksi 2>/dev/null || true
for _ in {1..30}; do pgrep -x Nooksi >/dev/null || break; sleep 0.1; done

if [[ -d "${installed_app}" ]]; then
    # Only the latest version is kept, outside iCloud Drive and as an archive,
    # so that macOS never finds two apps with the same identity.
    mkdir -p "${backup_directory}"
    ditto -c -k --sequesterRsrc --keepParent "${installed_app}" "${backup_directory}/nooksi-previous.zip"
    rm -rf "${installed_app}"
    print "Vorherige Version gesichert: ${backup_directory}/nooksi-previous.zip"
fi

ditto "${build_directory}/nooksi.app" "${installed_app}"
open "${installed_app}"
print "Installiert: ${installed_app}"
