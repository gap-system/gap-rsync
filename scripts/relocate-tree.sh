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

# Intermediate files. Normaliz' source tree is only needed to build it.
rm -rf pkg/normalizinterface/normaliz-*/ pkg/normalizinterface/normaliz-*.tar.gz pkg/log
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

    # licence texts of libraries taken from the distribution
    if pkg=$(rpm -qf --qf '%{NAME}' "$lib" 2> /dev/null); then
        mkdir -p "deps/licenses/$pkg"
        rpm -q --qf '%{NAME} %{VERSION}-%{RELEASE}\nLicense: %{LICENSE}\nSource: %{SOURCERPM}\nURL: %{URL}\n' \
            "$pkg" > "deps/licenses/$pkg/PACKAGE"
        rpm -qL "$pkg" | while IFS= read -r f; do [ ! -f "$f" ] || cp "$f" "deps/licenses/$pkg/"; done
    fi
done < /tmp/libs

# licence texts of libraries we compiled
for src in "$DEPS"/sources/*; do
    name=$(basename "$src"); name=${name%.tar.*}
    mkdir -p "deps/licenses/$name"
    tar xf "$src" -C "deps/licenses/$name" --strip-components=1 --no-same-owner --wildcards --no-wildcards-match-slash \
        '*/COPYING*' '*/LICENSE*' 2> /dev/null || :
done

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
