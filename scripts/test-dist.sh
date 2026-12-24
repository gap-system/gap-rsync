#!/bin/bash
#
# Test an unpacked GAP distribution on the current system.
#
#     test-dist.sh GAP_ROOT [quick]
#
# "quick" omits testinstall.g. Set TEST_NETWORK=1 to also test downloads.
set -uo pipefail

ROOT=$(cd "$1" && pwd -P)
MODE=${2:-full}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cd "$TMP"

errors=0
check() {   # check NAME EXPECTED_PATTERN < output
    tr -d '\r' > "$TMP/output"
    if grep -qE -- "$2" "$TMP/output"; then echo "ok    $1"
    else echo "FAIL  $1"; tail -n 15 "$TMP/output"; errors=$((errors + 1)); fi
}
run_gap() { "$ROOT/gap" -A -q -b --quitonbreak -K 8g "$@" 2>&1; }

find "$ROOT" -type f -perm -u+x -not -path '*/deps/*' > files
while IFS= read -r f; do
    [ "$(head -c4 "$f" | tr -d '\0')" = $'\x7fELF' ] && ldd "$f" 2>&1 | grep 'not found' | sed "s|^|$f: |"
done < files > missing
[ -s missing ] || echo none > missing
check "all shared libraries found" '^none$' < missing

check "arithmetic" '^2432902008176640000$' < <(
    run_gap -c 'Print(Factorial(20), "\n"); QUIT;' < /dev/null)

# Packages with a compiled part; an unloadable module makes LoadPackage fail.
# XGAP only loads when started from the xgap program.
cat > kernel.g <<'EOG'
bad := [];
for dir in DirectoriesLibrary("pkg") do
  for name in Difference(DirectoryContents(dir), ["xgap"]) do
    bin := Filename(dir, Concatenation(name, "/bin/", GAPInfo.Architecture));
    if name[1] = '.' or not IsDirectoryPath(bin) then continue; fi;
    Read(Filename(dir, Concatenation(name, "/PackageInfo.g")));
    pkg := GAPInfo.PackageInfoCurrent.PackageName;
    if LoadPackage(pkg, false) <> true then Add(bad, pkg); fi;
  od;
od;
Print("not loadable: ", bad, "\n");
QUIT;
EOG
check "packages with compiled code load" '^not loadable: \[  \]$' < <(run_gap kernel.g < /dev/null)

# the packages that could be loaded when the distribution was built
cat > versions.g <<EOG
Read("$ROOT/VERSIONS");
LoadAllPackages();
missing := Filtered(PackageVersions, p -> not IsPackageLoaded(LowercaseString(p[1])));
Print("missing: ", missing, "\n");
QUIT;
EOG
check "all packages load" '^missing: \[  \]$' < <(run_gap versions.g < /dev/null)

# the terminal database is at a different place on each system
if command -v script > /dev/null; then
    printf 'LoadPackage("browse",false);;NCurses.SetTerm();;r:=NCurses.getmaxyx(0);;NCurses.endwin();;Print("size ",Length(r),"\\n");QUIT;\n' > browse.g
    check "terminal control" 'size 2' < <(
        TERM=xterm script -qec "$ROOT/gap -A -q -b --quitonbreak browse.g" /dev/null < /dev/null 2>&1)
else
    echo "skip  terminal control"
fi

# so are the CA certificates
if [ -n "${TEST_NETWORK:-}" ]; then
    printf 'LoadPackage("curlinterface",false);;r:=DownloadURL("https://www.gap-system.org/");;Print(r,"\\n");QUIT;\n' > curl.g
    check "HTTPS download" 'success := true' < <(run_gap curl.g < /dev/null)
else
    echo "skip  HTTPS download"
fi

if command -v gcc > /dev/null; then
    "$ROOT/deps/set-gap-root.sh"
    cat > ext.c <<'EOC'
#include "gap_all.h"
static Obj FuncTESTEXT(Obj self) { return INTOBJ_INT(42); }
static StructGVarFunc GVarFuncs[] = { GVAR_FUNC_0ARGS(TESTEXT), { 0 } };
static Int InitKernel(StructInitInfo * m) { InitHdlrFuncsFromTable(GVarFuncs); return 0; }
static Int InitLibrary(StructInitInfo * m) { InitGVarFuncsFromTable(GVarFuncs); return 0; }
static StructInitInfo module = { .type = MODULE_DYNAMIC, .name = "ext", .initKernel = InitKernel, .initLibrary = InitLibrary };
StructInitInfo * Init__Dynamic(void) { return &module; }
EOC
    check "compiling a kernel extension" '^ext 42$' < <(
        "$ROOT/gac" -d ext.c -o ext.so 2>&1
        run_gap -c 'LoadDynamicModule("./ext.so"); Print("ext ", TESTEXT(), "\n"); QUIT;' < /dev/null)
else
    echo "skip  compiling a kernel extension"
fi

if [ "$MODE" != quick ]; then
    check "testinstall" 'No errors detected' < <(run_gap "$ROOT/tst/testinstall.g" < /dev/null)
fi

[ $errors -eq 0 ]
