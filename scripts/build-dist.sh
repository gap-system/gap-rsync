#!/bin/bash
#
# Build GAP and its packages and turn the result into a relocatable tarball.
# Runs inside the build container; use build.sh to call it.
#
#     build-dist.sh GAP_TARBALL OUTPUT_DIR
set -euo pipefail

TARBALL=$1
OUT=$2
SRC=$(cd "$(dirname "$0")/.." && pwd)
DEPS=/opt/gapdeps
JOBS=${JOBS:-$(nproc)}

# Fixed, so that paths which end up in binaries do not vary between builds
BUILD=/opt/gap-build

step() { echo; echo "=== $(date +%T) $*"; }

step "Unpacking $TARBALL"
rm -rf $BUILD && mkdir $BUILD
tar xf "$TARBALL" -C $BUILD --no-same-owner
NAME=$(ls $BUILD)
ROOT=$BUILD/gap
mv "$BUILD/$NAME" $ROOT
cd $ROOT

# GAP omits its build time if this is set
SOURCE_DATE_EPOCH=$(stat -c %Y configure)
export SOURCE_DATE_EPOCH

# Package build scripts unpack archives as root. Restoring the original owners
# is pointless, and fails in rootless containers.
export TAR_OPTIONS=--no-same-owner

# libtool otherwise records a value which depends on the host's stack limit
export lt_cv_sys_max_cmd_len=1572864

export PATH="$DEPS/bin:$PATH"
export PKG_CONFIG_PATH="$DEPS/lib/pkgconfig"
export CPATH="$DEPS/include"
export LIBRARY_PATH="$DEPS/lib"
export LD_LIBRARY_PATH="$DEPS/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

step "Compiling GAP"
./configure --with-gmp=$DEPS --with-readline=$DEPS
make -j"$JOBS"

step "Compiling packages"
build_packages() {
    (cd pkg && MAKEFLAGS=-j$(((JOBS + 4) / 5)) ../bin/BuildPackages.sh --parallel "$@") \
        >> "$OUT/packages.log" 2>&1
}
rm -f "$OUT/packages.log"

# HPCombi would require AVX on the user's machine
build_packages --add-package-config-Semigroups --disable-hpcombi \
    $(cd pkg && ls -d */ | grep -vxE '(grape|xgap)/')

# nauty, bundled with grape, otherwise uses what the build machine's CPU offers
printf 'enable_popcnt=no\nenable_clz=no\n' > $BUILD/nauty.site
CONFIG_SITE=$BUILD/nauty.site build_packages grape

# xgap 4.x expects the "const" in the prototypes of newer libXaw versions,
# which GCC 14 no longer tolerates otherwise
CFLAGS="-g -O2 -Wno-error=incompatible-pointer-types" build_packages xgap

# the log also contains dates and blank lines
failed=$(cd pkg && for p in $(grep -E '^[^ ]+$' log/fail.log || :); do [ -d "$p" ] && echo "$p"; done | sort || :)
echo "Failed packages:" ${failed:-none}
unexpected=$(comm -23 <(echo "$failed" | sed '/^$/d') <(sed '/^#/d;/^$/d' "$SRC/known-failures.txt" | sort))
if [ -n "$unexpected" ]; then
    mkdir -p "$OUT/failed" && for p in $unexpected; do cp pkg/log/"$p".* "$OUT/failed/"; done
    echo "ERROR: unexpected package build failures:" $unexpected >&2
    [ -n "${KEEP_GOING:-}" ] || exit 1
fi

step "Making the tree relocatable"
"$SRC/scripts/relocate-tree.sh" $ROOT

step "Checking the result"
"$SRC/scripts/audit.sh" $ROOT

step "Recording package versions"
# read by genCHANGES and test-dist.sh
(cd $ROOT && env -u LD_LIBRARY_PATH ./gap -A -q -b --quitonbreak -K 8g "$SRC/scripts/versions.g" < /dev/null)

step "Packing"
DIST=$NAME-linux-x86_64
mv $ROOT "$BUILD/$DIST"
pack() { tar cf - --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$SOURCE_DATE_EPOCH" "$@"; }
pack -C $BUILD "$DIST" | gzip -n -6 > "$OUT/$DIST.tar.gz"

# the GPL also asks for the scripts used to compile and install
mkdir "$BUILD/$DIST-sources"
cp -r $DEPS/sources "$BUILD/$DIST-sources/libraries"
(cd "$SRC" && cp -r --parents LICENSE README.md build.sh known-failures.txt container scripts "$BUILD/$DIST-sources/")
pack -C $BUILD --mode=u+rw,go+r,go-w "$DIST-sources" > "$OUT/$DIST-sources.tar"

(cd "$OUT" && for f in "$DIST.tar.gz" "$DIST-sources.tar"; do sha256sum "$f" | tee "$f.sha256"; done)
