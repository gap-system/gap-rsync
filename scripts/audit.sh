#!/bin/bash
#
# Check that the binaries in a relocated GAP tree are portable.
#
#     audit.sh GAP_ROOT
set -euo pipefail

cd "$1"
MAX_GLIBC=2.28
MAX_GLIBCXX=3.4.25      # GCC 8, as in RHEL 8 and Debian 10
SYSTEM_LIBS='^(ld-linux.*|lib(c|m|dl|rt|pthread|resolv|util|stdc\+\+|gcc_s))\.so'

errors=0
fail() { echo "ERROR: $*"; errors=$((errors + 1)); }

# check_version FILE SYMBOLS PREFIX MAX
check_version() {
    local newest
    newest=$(grep -oE "\b$3_[0-9.]+" <<< "$2" | sed "s/$3_//" | sort -Vu | tail -1 || :)
    [ -z "$newest" ] || [ "$(printf '%s\n' "$newest" "$4" | sort -V | tail -1)" = "$4" ] ||
        fail "$1 needs $3_$newest"
}

count=0
while IFS= read -r f; do
    [ "$(head -c4 "$f" | tr -d '\0')" = $'\x7fELF' ] || continue
    dynamic=$(readelf -dW "$f" 2> /dev/null || :)
    grep -q 'Dynamic section' <<< "$dynamic" || continue
    count=$((count + 1))

    symbols=$(objdump -T "$f" | grep -F '*UND*' || :)
    check_version "$f" "$symbols" GLIBC $MAX_GLIBC
    check_version "$f" "$symbols" GLIBCXX $MAX_GLIBCXX
    if grep -q GLIBC_PRIVATE <<< "$symbols"; then fail "$f uses private glibc symbols"; fi

    rpath=$(sed -n 's/.*R.*PATH.*\[\(.*\)\]/\1/p' <<< "$dynamic")
    if tr : '\n' <<< "$rpath" | grep -qv -e '^\$ORIGIN' -e '^$'; then fail "$f has rpath $rpath"; fi

    # every needed library must come from the system or our tree
    while IFS= read -r lib; do
        [ -n "$lib" ] || continue
        if [[ $lib =~ $SYSTEM_LIBS ]]; then continue; fi
        found=
        for dir in $(tr : ' ' <<< "$rpath"); do
            [ ! -e "$(dirname "$f")${dir#\$ORIGIN}/$lib" ] || found=1
        done
        [ -n "$found" ] || fail "$f: cannot find $lib"
    done < <(sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' <<< "$dynamic")

    # AVX and POPCNT instructions crash older CPUs, which misread LZCNT as BSR.
    # The bundled libraries choose such code at runtime, code from GAP packages
    # usually does not.
    case $f in ./deps/lib/*) ;; *)
        newer=$(objdump -d --no-show-raw-insn "$f" |
            grep -oE '%[yz]mm[0-9]|\bv(mov|add|mul|p[a-z]+)[a-z0-9]* .*%xmm|\b(popcnt|lzcnt)' | head -1 || :)
        [ -z "$newer" ] || fail "$f needs a newer CPU: $newer" ;;
    esac
done < <(find . -type f \( -perm -u+x -o -name '*.so*' \))

echo "Checked $count binaries, found $errors problems"
[ "$errors" -eq 0 ]
