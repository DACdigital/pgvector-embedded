#!/usr/bin/env bash
# Builds pgvector for one platform from source: PostgreSQL $PG_VERSION is built first (its headers,
# pg_config and, on macOS, the postgres binary that vector.dylib links against as bundle loader),
# then pgvector $PGVECTOR_VERSION against it. Both sources are checked against versions.env.
#
# Usage: ./build.sh <platform>   (linux-x64, linux-arm64: inside debian:12; darwin-*: on macOS)
# Output: dist/pgvector-<version>-pg<pg>-<platform>.tar.gz with
#   lib/vector.so or lib/vector.dylib
#   share/extension/vector.control, share/extension/vector--<version>.sql
set -euo pipefail

platform=${1:?usage: build.sh <platform>}
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=versions.env
. "$here/versions.env"

case "$platform" in
  linux-x64 | linux-arm64)
    library=vector.so
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq >/dev/null
    apt-get install -y -qq --no-install-recommends build-essential ca-certificates curl bzip2 bison flex >/dev/null
    jobs=$(nproc)
    ;;
  darwin-arm64 | darwin-x64)
    library=vector.dylib
    export MACOSX_DEPLOYMENT_TARGET=11.0
    jobs=$(sysctl -n hw.ncpu)
    ;;
  *)
    echo "build.sh: unknown platform $platform" >&2
    exit 2
    ;;
esac

sha256() {
  if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

fetch() {
  local url=$1 file=$2 expected=$3
  curl -fsSL --retry 3 "$url" -o "$file"
  local actual
  actual=$(sha256 "$file")
  if [ "$actual" != "$expected" ]; then
    echo "build.sh: $url has sha256 $actual, versions.env expects $expected" >&2
    exit 1
  fi
}

work=$(mktemp -d)
prefix="$work/pg"

echo "== PostgreSQL $PG_VERSION"
fetch "https://ftp.postgresql.org/pub/source/v$PG_VERSION/postgresql-$PG_VERSION.tar.bz2" \
  "$work/postgresql.tar.bz2" "$PG_SHA256"
mkdir "$work/postgresql"
tar -xjf "$work/postgresql.tar.bz2" -C "$work/postgresql" --strip-components=1
# Only what pgvector needs; these options do not change the module ABI (PG_MODULE_MAGIC).
(cd "$work/postgresql" && ./configure --quiet --prefix="$prefix" --without-icu --without-readline --without-zlib)
make -s -j"$jobs" -C "$work/postgresql" >/dev/null
make -s -C "$work/postgresql" install >/dev/null

echo "== pgvector $PGVECTOR_VERSION"
fetch "https://github.com/pgvector/pgvector/archive/refs/tags/v$PGVECTOR_VERSION.tar.gz" \
  "$work/pgvector.tar.gz" "$PGVECTOR_SHA256"
mkdir "$work/pgvector"
tar -xzf "$work/pgvector.tar.gz" -C "$work/pgvector" --strip-components=1
# OPTFLAGS="": no -march=native, so the library runs on any CPU of the architecture.
make -s -C "$work/pgvector" PG_CONFIG="$prefix/bin/pg_config" OPTFLAGS="" >/dev/null

out="$work/out"
mkdir -p "$out/lib" "$out/share/extension"
cp "$work/pgvector/$library" "$out/lib/$library"
cp "$work/pgvector/vector.control" "$out/share/extension/vector.control"
cp "$work/pgvector/sql/vector--$PGVECTOR_VERSION.sql" "$out/share/extension/vector--$PGVECTOR_VERSION.sql"
case "$platform" in
  linux-*) strip --strip-unneeded "$out/lib/$library" ;;
  darwin-*) strip -x "$out/lib/$library" ;;
esac
grep -q "^default_version = '$PGVECTOR_VERSION'$" "$out/share/extension/vector.control"

mkdir -p "$here/dist"
archive="$here/dist/pgvector-$PGVECTOR_VERSION-pg$PG_VERSION-$platform.tar.gz"
tar -czf "$archive" -C "$out" lib share
echo "== $archive"
