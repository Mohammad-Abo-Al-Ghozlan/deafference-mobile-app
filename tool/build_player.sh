#!/usr/bin/env bash
# Builds the offline player from the web engine at the checked-out commit, then checks it headless.
#
#   WEB_REPO=../Deafference-my-vision-fatima tool/build_player.sh
#
# Commit assets/player/, player/ENGINE_VERSION and player/fixtures/ afterwards: the app bundles
# the built files, so a build is reproducible from this repo alone.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
: "${WEB_REPO:?Set WEB_REPO to a checkout of Deafference-my-vision-fatima at the commit to ship}"
WEB_REPO="$(cd "$WEB_REPO" && pwd)"
export WEB_REPO

if [[ -z "${ENGINE_VERSION:-}" ]] && git -C "$WEB_REPO" rev-parse --short HEAD >/dev/null 2>&1; then
  ENGINE_VERSION="$(git -C "$WEB_REPO" rev-parse --short HEAD)"
  export ENGINE_VERSION
fi

cd "$repo/player"
npm ci
npm run sync-assets
npm run build
npm run typecheck
npm run smoke

echo "Player built from engine $(cat ENGINE_VERSION)."
echo "Next: node ../tool/gen_matcher_fixtures.mjs if the web matcher changed, then commit."
