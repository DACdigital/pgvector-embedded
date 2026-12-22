# pgvector-embedded

[pgvector](https://github.com/pgvector/pgvector) built from source for the
[embedded-postgres](https://github.com/leinelissen/embedded-postgres) binaries that the DAC.digital
demo template runs on salespeople's laptops. Online and in CI the demos use the same pgvector
version from their PostgreSQL images; this repository gives the laptops exactly that version.

## What a release contains

One archive per platform (`linux-x64`, `linux-arm64`, `darwin-arm64`, `darwin-x64`),
`pgvector-<pgvector>-pg<postgres>-<platform>.tar.gz`:

```
lib/vector.so | lib/vector.dylib
share/extension/vector.control
share/extension/vector--<pgvector>.sql
```

PostgreSQL loads it from any directory:
`-c extension_control_path='$system:<dir>/share' -c dynamic_library_path='$libdir:<dir>/lib'`
(PostgreSQL 18 or newer).

## How it is built

- Versions and source checksums: `versions.env`.
- `build.sh` builds PostgreSQL from source (headers, `pg_config`, and on macOS the binary
  `vector.dylib` links against), then pgvector with `OPTFLAGS=""` (no `-march=native`). Linux
  builds run in Debian 12, so the library needs at most glibc 2.36.
- `test.sh` loads every build into the real `@embedded-postgres/<platform>` binaries
  (`prepare-embedded.sh`), creates the extension, checks its version and that an HNSW index is
  used.
- On a `v*` tag GitHub Actions publishes a release; each archive has build provenance:

  ```sh
  gh attestation verify pgvector-1.0.0-pg18.7-darwin-arm64.tar.gz --repo DACdigital/pgvector-embedded
  ```

## Releasing a new version

Change `versions.env` (new sha256 values), push, check the build, then tag `v<pgvector>-pg<postgres>`
(for example `v1.0.0-pg18.7`).

## Licence

The build scripts: MIT (`LICENSE`). pgvector: PostgreSQL License,
https://github.com/pgvector/pgvector/blob/master/LICENSE. PostgreSQL: PostgreSQL License.
