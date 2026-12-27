#!/bin/zsh
# Signs one release archive and writes dist/appcast.xml: generate-appcast.sh <version>
# Release notes come from docs/releases/<version>.md if it exists.
set -euo pipefail

script_directory="${0:A:h}"
project_directory="${script_directory:h}"
source "${script_directory}/update-channel.sh"
version="${1:?Version fehlt}"
archive_name="Nooksi-${version}-macOS.zip"
archive="${project_directory}/dist/${archive_name}"
notes="${project_directory}/docs/releases/${version}.md"
appcast="${project_directory}/dist/appcast.xml"

if [[ ! -x "${sparkle_tools}/generate_appcast" ]]; then
    print -u2 "Sparkles Werkzeuge fehlen unter ${sparkle_tools}. Baue nooksi einmal oder setze SPARKLE_BIN_PATH."
    exit 1
fi
if [[ ! -f "${archive}" ]]; then
    print -u2 "${archive} fehlt. Erzeuge zuerst ein Release mit scripts/package-release.sh."
    exit 1
fi

# Only this version: older archives in dist would end up in the feed as well.
work_directory="$(mktemp -d)"
trap 'rm -rf "${work_directory}"' EXIT
cp "${archive}" "${work_directory}/"
[[ ! -f "${notes}" ]] || cp "${notes}" "${work_directory}/${archive_name:r}.md"

key_options=()
[[ -z "${SPARKLE_ED_KEY_FILE:-}" ]] || key_options=(--ed-key-file "${SPARKLE_ED_KEY_FILE}")
"${sparkle_tools}/generate_appcast" "${key_options[@]}" \
    --download-url-prefix "${NOOKSI_DOWNLOAD_PREFIX:-${repository_url}/releases/download/v${version}/}" \
    --link "${repository_url}/releases" --embed-release-notes "${work_directory}"

if ! grep -q 'sparkle:edSignature=' "${work_directory}/appcast.xml"; then
    print -u2 "Der Appcast ist nicht signiert. Liegt der Schlüssel im Schlüsselbund? Siehe scripts/setup-updates.sh"
    exit 1
fi
mv -f "${work_directory}/appcast.xml" "${appcast}"
print "Signierter Appcast: ${appcast}"
