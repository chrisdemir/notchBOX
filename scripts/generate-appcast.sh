#!/bin/zsh
set -euo pipefail

script_directory="${0:A:h}"
project_directory="${script_directory:h}"
releases_directory="${project_directory}/dist"
sparkle_tools="${SPARKLE_BIN_PATH:-}"

if [[ -z "${sparkle_tools}" || ! -x "${sparkle_tools}/generate_appcast" ]]; then
    print -u2 "Setze SPARKLE_BIN_PATH auf den Ordner mit Sparkles generate_appcast und sign_update Werkzeugen."
    exit 1
fi

if [[ ! -d "${releases_directory}" ]]; then
    print -u2 "Noch kein dist-Ordner vorhanden. Erzeuge zuerst ein notarisiertes Release."
    exit 1
fi

"${sparkle_tools}/generate_appcast" "${releases_directory}"

print "Signierter Sparkle-Appcast aktualisiert: ${releases_directory}/appcast.xml"
