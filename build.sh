#!/bin/bash
#
# Build a relocatable binary distribution of GAP for Linux x86_64.
#
#     ./build.sh gap-X.Y.Z.tar.gz [OUTPUT_DIR]
#
# Needs only docker or podman; set CONTAINER_ENGINE to choose one.
set -euo pipefail

[ $# -ge 1 ] || { echo "usage: $0 gap-X.Y.Z.tar.gz [OUTPUT_DIR]" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")" && pwd)
TARBALL=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
[ -f "$TARBALL" ] || { echo "$TARBALL: no such file" >&2; exit 2; }
mkdir -p "${2:-out}"
OUT=$(cd "${2:-out}" && pwd)

PLATFORM=linux/amd64
IMAGE=gap-rsync-build

ENGINE=${CONTAINER_ENGINE:-}
for candidate in docker podman; do
    [ -n "$ENGINE" ] || ! command -v $candidate > /dev/null || ENGINE=$candidate
done
[ -n "$ENGINE" ] || { echo "need docker or podman" >&2; exit 1; }

"$ENGINE" build --platform $PLATFORM -t $IMAGE "$HERE/container"
"$ENGINE" run --rm --platform $PLATFORM \
    -v "$HERE:/src:ro" -v "$TARBALL:/input/$(basename "$TARBALL"):ro" -v "$OUT:/out" \
    $IMAGE /src/scripts/build-dist.sh "/input/$(basename "$TARBALL")" /out
