#!/bin/bash
#
# Print the install script for a release.
#
#     make-installer.sh VERSION TAG ARCHIVE_SHA256_FILE
set -euo pipefail

VERSION=$1
URL=https://github.com/${GITHUB_REPOSITORY:-gap-system/gap-rsync}/releases/download/$2
SHA256=$(cut -d' ' -f1 "$3")
[[ $SHA256 =~ ^[0-9a-f]{64}$ ]] || { echo "$3: not a checksum file" >&2; exit 1; }

sed "s|@VERSION@|$VERSION|g;s|@URL@|$URL|g;s|@SHA256@|$SHA256|g" "$(dirname "$0")/../install.sh.in"
