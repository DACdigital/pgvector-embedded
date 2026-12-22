#!/usr/bin/env bash
# Downloads @embedded-postgres/<platform> of versions.env from npm into ./embedded and restores
# its symlinks, as its postinstall does. Needs node and npm.
#
# Usage: ./prepare-embedded.sh <platform>
set -euo pipefail

platform=${1:?usage: prepare-embedded.sh <platform>}
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=versions.env
. "$here/versions.env"

rm -rf "$here/embedded"
mkdir "$here/embedded"
cd "$here/embedded"
tarball=$(npm pack --silent "@embedded-postgres/$platform@$EMBEDDED_POSTGRES_VERSION")
tar -xzf "$tarball"
node package/scripts/hydrate-symlinks.js
echo "== @embedded-postgres/$platform@$EMBEDDED_POSTGRES_VERSION in $here/embedded"
