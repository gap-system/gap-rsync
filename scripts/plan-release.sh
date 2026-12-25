#!/bin/bash
#
# Decide what to build, as NAME=VALUE lines for a GitHub workflow.
#
#     plan-release.sh [VERSION [REVISION]]
#
# Without VERSION, take the latest stable GAP release. A REVISION (2, 3, ...)
# releases the same GAP version again, say with updated libraries.
set -euo pipefail

GAP_REPO=gap-system/gap
REPO=${GITHUB_REPOSITORY:-gap-system/gap-rsync}
die() { echo "error: $*" >&2; exit 1; }

latest=$(gh api "repos/$GAP_REPO/releases/latest" --jq .tag_name)
version=${1:-${latest#v}}
revision=${2:-}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+(-(alpha|beta|rc)[0-9]+)?$ ]] || die "invalid GAP version '$version'"
[[ $revision =~ ^([2-9]|[1-9][0-9]+)?$ ]] || die "invalid revision '$revision', use 2, 3, ..."

release=$(gh api "repos/$GAP_REPO/releases/tags/v$version" --jq '.prerelease, .assets[].name')
for asset in "gap-$version.tar.gz" "gap-$version.tar.gz.sha256"; do
    grep -qxF "$asset" <<< "$release" || die "GAP $version has no $asset"
done

tag=v$version${revision:+-$revision}
tags=$(gh api --paginate "repos/$REPO/releases" --jq '.[].tag_name')
echo "version=$version"
echo "tag=$tag"
echo "prerelease=$(head -n 1 <<< "$release")"
echo "latest=$([ "v$version" = "$latest" ] && echo true || echo false)"
echo "released=$(grep -qxF "$tag" <<< "$tags" && echo true || echo false)"
