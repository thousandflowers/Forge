#!/bin/bash
#
# The single place the version comes from: the newest v* tag, or a development
# placeholder when the tree has no tags. FORGE_VERSION says it instead, for a
# release built to be looked at before its tag exists.
set -uo pipefail
cd "$(dirname "$0")/.."

if [ -n "${FORGE_VERSION:-}" ]; then
  echo "$FORGE_VERSION"
elif TAG="$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null)" && [ -n "$TAG" ]; then
  echo "${TAG#v}"
else
  echo "0.0.0-dev"
fi
