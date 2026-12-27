# Shared by the release scripts. The feed is a file in the newest GitHub release,
# so only a published release reaches users, never a branch or a commit.
repository_url="https://github.com/chrisdemir/notchBOX"
sparkle_feed_url="${SPARKLE_FEED_URL:-${repository_url}/releases/latest/download/appcast.xml}"
# Public half of the key that signs updates. Installed copies accept nothing else,
# so it must never change once a release carries it.
public_key_file="${project_directory}/scripts/sparkle-public-key.txt"
sparkle_public_key="${SPARKLE_PUBLIC_ED_KEY:-}"
[[ -n "${sparkle_public_key}" || ! -f "${public_key_file}" ]] || sparkle_public_key="$(<"${public_key_file}")"
nooksi_build_directory="${NOOKSI_BUILD_DIRECTORY:-${HOME}/Library/Caches/nooksi-build}"
sparkle_tools="${SPARKLE_BIN_PATH:-${nooksi_build_directory}/artifacts/sparkle/Sparkle/bin}"
