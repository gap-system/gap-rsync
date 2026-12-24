#!/bin/sh
#
# Tell the files used to compile GAP kernel extensions where this copy of GAP
# is. Needed only for that purpose; GAP itself runs from any directory.
set -eu

cd "$(dirname "$0")/.."
new=$(pwd -P)
old=$(cat deps/gap-root)
[ "$old" != "$new" ] || exit 0

case $new in
    *[\|\\\&\ ]*) echo "$new: unsupported character in path" >&2; exit 1 ;;
esac

while IFS= read -r file; do
    sed "s|$old|$new|g" "$file" > "$file.tmp"
    cat "$file.tmp" > "$file"       # keeps the permissions
    rm "$file.tmp"
done < deps/files-with-gap-root
echo "$new" > deps/gap-root
