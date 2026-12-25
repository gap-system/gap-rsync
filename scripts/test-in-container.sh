#!/bin/bash
#
# Install and test a distribution archive in a container.
#
#     test-in-container.sh IMAGE DIRECTORY
#
# DIRECTORY has the archive and its install.sh. Uses docker or podman, see
# CONTAINER_ENGINE in build.sh.
set -euo pipefail

IMAGE=$1
DIR=$(cd "$2" && pwd)
SRC=$(cd "$(dirname "$0")" && pwd)
ENGINE=${CONTAINER_ENGINE:-$(command -v docker || command -v podman)}

"$ENGINE" run --rm -i --platform linux/amd64 -e LANG=C.UTF-8 -e LC_ALL=C.UTF-8 \
    -v "$SRC:/scripts:ro" -v "$DIR:/dist:ro" "$IMAGE" bash -s << 'END'
set -euo pipefail
. /etc/os-release
case $ID-$VERSION_ID in
    debian-10 | ubuntu-20.04) ;;    # test the bare system
    debian-* | ubuntu-*)
        apt-get update -q
        DEBIAN_FRONTEND=noninteractive apt-get install -qy --no-install-recommends gcc libc6-dev ca-certificates ;;
    rocky-*) $(command -v dnf || command -v microdnf) install -y findutils ;;
    fedora-*) dnf install -y findutils gcc diffutils ;;
esac > /tmp/setup.log 2>&1 || { cat /tmp/setup.log; exit 1; }

sh /dist/install.sh --prefix /opt/test --archive /dist/gap-*-linux-x86_64.tar.gz
root=$(dirname "$(readlink /opt/test/bin/gap)")
[ "$(/opt/test/bin/gap -A -q -b --quitonbreak -K 8g -c 'Print(6*7,"\n"); QUIT;' < /dev/null)" = 42 ]
if [ -n "$(ls /etc/ssl/certs 2> /dev/null)" ]; then export TEST_NETWORK=1; fi
bash /scripts/test-dist.sh "$root"
END
