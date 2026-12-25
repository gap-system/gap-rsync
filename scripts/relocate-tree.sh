#!/bin/bash
#
# Turn a compiled GAP tree into one that works from any directory:
# bundle the shared libraries it needs, and make all library paths relative.
#
#     relocate-tree.sh GAP_ROOT
set -euo pipefail

ROOT=$1
DEPS=/opt/gapdeps
cd "$ROOT"

# Provided by the target system. libstdc++ is among them because an old bundled
# copy would break kernel extensions users compile with a newer compiler.
SYSTEM_LIBS='^(ld-linux.*|lib(c|m|dl|rt|pthread|resolv|util|nsl|crypt|stdc\+\+|gcc_s))\.so'

is_elf() { [ "$(head -c4 "$1" | tr -d '\0')" = $'\x7fELF' ]; }

# all dynamically linked files below the given directories
elf_files() {
    find "$@" -type f \( -perm -u+x -o -name '*.so*' \) -print | while IFS= read -r f; do
        if is_elf "$f" && readelf -d "$f" 2> /dev/null | grep -q 'Dynamic section'; then echo "$f"; fi
    done
}

# Intermediate files. The normaliz sources are not part of GAP's own archive but
# downloaded while compiling, so keep them with those of the libraries.
mv pkg/normalizinterface/normaliz-*.tar.gz "$DEPS/sources/"
rm -rf pkg/normalizinterface/normaliz-*/ pkg/log
find . -type f \( -name '*.o' -o -name '*.lo' -o -name '*.la' -o -name '*.lai' \
    -o -name '*.a' -o -path '*/gen/src/*.d' -o -name config.log \) -delete
find pkg -type d -name .deps -prune -exec rm -rf {} +
rm -rf build/obj build/deps

echo "Collecting libraries"
mkdir -p deps/lib deps/include deps/licenses
elf_files . > /tmp/elf-files
xargs -d '\n' -n1 ldd < /tmp/elf-files | sed -n 's/.* => \(\/[^ ]*\) .*/\1/p' | sort -u > /tmp/libs
if xargs -d '\n' -n1 ldd < /tmp/elf-files | grep 'not found'; then exit 1; fi

while IFS= read -r lib; do
    base=$(basename "$lib")
    case $(realpath "$lib") in "$ROOT"/*) continue ;; esac
    if [[ $base =~ $SYSTEM_LIBS ]]; then continue; fi
    cp -L "$lib" "deps/lib/$base"
    chmod 755 "deps/lib/$base"

    # libraries from the distribution, as opposed to those we compiled
    if srpm=$(rpm -qf --qf '%{SOURCERPM}' "$lib" 2> /dev/null); then
        [ -f "$DEPS/sources/$srpm" ] || { echo "ERROR: no sources for $lib ($srpm)" >&2; exit 1; }
    fi
done < /tmp/libs

echo "Collecting licences"
for src in "$DEPS"/sources/*; do
    name=$(basename "$src"); name=${name%.src.rpm}; name=${name%.tar.*}
    dest=$PWD/deps/licenses/$name
    mkdir -p "$dest"
    archives=$src
    if [[ $src = *.src.rpm ]]; then
        rm -rf /tmp/srpm && mkdir /tmp/srpm
        rpm2cpio "$src" | (cd /tmp/srpm && cpio -id --quiet '*.tar.*')
        archives=$(ls /tmp/srpm/*.tar.*)
    fi
    for archive in $archives; do
        tar xf "$archive" -C "$dest" --strip-components=1 --no-same-owner --wildcards --no-wildcards-match-slash \
            '*/COPYING*' '*/LICENSE*' '*/README' '*/Documentation/licenses/COPYING*' 2> /dev/null || :
    done
    # zlib has its licence in the README
    if ls "$dest" | grep -q -e COPYING -e LICENSE; then rm -f "$dest/README"; fi
    [ -n "$(ls "$dest")" ] || { echo "ERROR: no licence found in $src" >&2; exit 1; }
done
cat > deps/licenses/README << 'END'
Licences of the libraries in deps/lib and of normaliz. Their sources are in the
file ending in "-sources.tar" of the same release at
https://github.com/gap-system/gap-rsync/releases
END

echo "Setting relative library paths"
elf_files . > /tmp/elf-files
while IFS= read -r f; do
    dir=$(dirname "$f")
    rpath=
    while IFS= read -r lib; do
        if [ -e "deps/lib/$lib" ]; then
            target=deps/lib
        else
            target=$(ldd "$f" | sed -n "s|^\t$lib => $ROOT/\(.*\)/[^/]* (.*|\1|p;s|^\t$lib => $ROOT/[^/]* (.*|.|p" | head -1)
            [ -n "$target" ] || continue
        fi
        entry='$ORIGIN/'$(realpath -m --relative-to="$dir" "$target")
        case ":$rpath:" in *":$entry:"*) ;; *) rpath=$rpath${rpath:+:}$entry ;; esac
    done < <(patchelf --print-needed "$f")
    strip --strip-debug "$f"
    if [ -n "$rpath" ]; then patchelf --set-rpath "$rpath" "$f"; else patchelf --remove-rpath "$f"; fi
done < /tmp/elf-files

# GAP's headers include gmp.h, so compiling kernel extensions needs it
cp $DEPS/include/gmp.h deps/include/
ln -s libgmp.so.10 deps/lib/libgmp.so

# Text files used to compile kernel extensions cannot use relative paths, so
# set-gap-root.sh substitutes the actual location.
echo "Replacing build paths"
sed -i "s|$DEPS|$ROOT/deps|g" sysinfo.gap gac libgap.pc GNUmakefile
grep -rlIF "$ROOT" . > /tmp/with-path || :
grep -xE '\./(sysinfo\.gap|gac|libgap\.pc|GNUmakefile|config\.status|build/.*)' /tmp/with-path |
    sed 's|^\./||' | sort > deps/files-with-gap-root
echo "$ROOT" > deps/gap-root
cp "$(dirname "$0")/set-gap-root.sh" deps/
