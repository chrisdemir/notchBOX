#!/bin/zsh
# Run once: creates the key that signs updates. The private half stays in the
# login keychain, the public half goes to scripts/sparkle-public-key.txt.
set -euo pipefail

script_directory="${0:A:h}"
project_directory="${script_directory:h}"
source "${script_directory}/update-channel.sh"

if [[ ! -x "${sparkle_tools}/generate_keys" ]]; then
    swift package --package-path "${project_directory}" --scratch-path "${nooksi_build_directory}" resolve
fi

# Creates a key only if the keychain has none.
"${sparkle_tools}/generate_keys" >/dev/null
public_key="$("${sparkle_tools}/generate_keys" -p)"
if [[ -s "${public_key_file}" && "$(<"${public_key_file}")" != "${public_key}" ]]; then
    print -u2 "Der Schlüssel im Schlüsselbund passt nicht zu ${public_key_file}."
    print -u2 "Importiere die Sicherung mit: ${sparkle_tools}/generate_keys -f <Datei>"
    exit 1
fi
print "${public_key}" > "${public_key_file}"
print "Öffentlicher Schlüssel: ${public_key_file}"
print "Sichere den privaten Schlüssel im Passwortmanager. Ohne ihn erreichen Updates niemanden mehr:"
print "  ${sparkle_tools}/generate_keys -x ~/Desktop/nooksi-update-key.txt"
