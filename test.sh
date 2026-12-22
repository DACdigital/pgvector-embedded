#!/usr/bin/env bash
# Loads a built archive into the PostgreSQL that the demo template really runs: the
# @embedded-postgres/<platform> binaries of versions.env, prepared by prepare-embedded.sh in
# ./embedded. Checks that CREATE EXTENSION gives the expected version and that an HNSW index is
# used; on Linux also that the library needs at most glibc $MAX_GLIBC (Debian 12).
# PostgreSQL refuses to run as root: run this as an ordinary user.
#
# Usage: ./test.sh <platform>
set -euo pipefail

MAX_GLIBC=2.36
platform=${1:?usage: test.sh <platform>}
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=versions.env
. "$here/versions.env"

archive="$here/dist/pgvector-$PGVECTOR_VERSION-pg$PG_VERSION-$platform.tar.gz"
native="$here/embedded/package/native"
[ -f "$archive" ] || { echo "test.sh: no $archive" >&2; exit 1; }
[ -x "$native/bin/postgres" ] || { echo "test.sh: no embedded PostgreSQL in $native" >&2; exit 1; }

work=$(mktemp -d)
mkdir "$work/ext"
tar -xzf "$archive" -C "$work/ext"

case "$platform" in
  linux-*)
    export LD_LIBRARY_PATH="$native/lib"
    needed=$(objdump -T "$work/ext/lib/vector.so" | grep -oE 'GLIBC_[0-9.]+' | sed 's/GLIBC_//' | sort -V | tail -n 1)
    newest=$(printf '%s\n%s\n' "$needed" "$MAX_GLIBC" | sort -V | tail -n 1)
    if [ "$newest" != "$MAX_GLIBC" ]; then
      echo "test.sh: vector.so needs glibc $needed, more than $MAX_GLIBC" >&2
      exit 1
    fi
    echo "glibc needed: $needed"
    ;;
  darwin-*) export DYLD_LIBRARY_PATH="$native/lib" ;;
esac

"$native/bin/postgres" --version
"$native/bin/initdb" -D "$work/data" -U postgres -A trust >/dev/null
printf '%s\n' \
  "CREATE EXTENSION vector;" \
  "SELECT extversion FROM pg_extension WHERE extname = 'vector';" \
  "CREATE TABLE items (id int, embedding vector(3));" \
  "INSERT INTO items SELECT g, ARRAY[random(), random(), random()]::vector FROM generate_series(1, 2000) g;" \
  "CREATE INDEX ON items USING hnsw (embedding vector_cosine_ops);" \
  "SET enable_seqscan = off;" \
  "EXPLAIN SELECT id FROM items ORDER BY embedding <=> '[0.1,0.2,0.3]' LIMIT 3;" \
  "SELECT count(*) AS found FROM (SELECT id FROM items ORDER BY embedding <=> '[0.1,0.2,0.3]' LIMIT 3) s;" |
  "$native/bin/postgres" --single -D "$work/data" \
    -c "extension_control_path=\$system:$work/ext/share" \
    -c "dynamic_library_path=\$libdir:$work/ext/lib" \
    postgres >"$work/out.txt" 2>&1 || true

fail() {
  echo "test.sh: $1" >&2
  cat "$work/out.txt" >&2
  exit 1
}
grep -q 'ERROR\|FATAL' "$work/out.txt" && fail "PostgreSQL reported an error"
grep -q "extversion = \"$PGVECTOR_VERSION\"" "$work/out.txt" || fail "extension version is not $PGVECTOR_VERSION"
grep -q 'Index Scan using items_embedding_idx' "$work/out.txt" || fail "the HNSW index is not used"
grep -q 'found = "3"' "$work/out.txt" || fail "the query did not return 3 rows"
echo "== $platform: pgvector $PGVECTOR_VERSION loads in embedded-postgres $EMBEDDED_POSTGRES_VERSION, HNSW works"
