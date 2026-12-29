# Cinderstore

[![CI](https://github.com/DanielCuevas1208/cinderstore/actions/workflows/ci.yml/badge.svg)](https://github.com/DanielCuevas1208/cinderstore/actions/workflows/ci.yml)

Use Cinderstore for a local catalog that needs durable writes, restart recovery, and background compaction.

Cinderstore is an embedded key-value store written in Crystal using only the standard library.

[Detailed reference](REFERENCE.md) · [Use the library](REFERENCE.md#use-the-library) · [Architecture](REFERENCE.md#architecture) · [Configuration](REFERENCE.md#configuration)

[Roadmap and acceptance checks](ROADMAP.md)

## Quick start: catalog lookup

Prerequisite: install Crystal 1.21 or newer.

Run the local catalog walkthrough.

```console
crystal run examples/server_demo.cr
```

Expected result:

```text
PUT forge-hammer => OK
INDEXSTART       => {"name":"by-material","state":"building",...}
INDEXBUILD       => ERR 2 {"name":"by-material","state":"building",...}
QUERY            => ROW forge-hammer
SHUTDOWN         => BYE
```

Cinderstore has no runtime dependencies. Do not run `shards install`.

Run the deterministic checks.

```console
crystal tool format --check
crystal spec
```

Build the command line tool.

```console
shards build --production
```

Run the demo.

```console
bin/cinderstore demo
```

Run the demo in fast mode.

```console
bin/cinderstore demo --no-checksums
```

Run the storage walkthrough.

```console
crystal run examples/demo.cr
```

## Wire demo

The wire demo writes a catalog, builds a JSON index, deletes one row, and streams bounded reads.

```text
PUT forge-hammer => OK
PUT forge-tongs  => OK
FLUSH            => OK
INDEXSTART       => {"name":"by-material","state":"building",...}
INDEXBUILD       => ERR 2 {"name":"by-material","state":"building",...}
GET missing      => NOT_FOUND
DEL forge-tongs  => OK
SCANPREFIX       => ROW forge-hammer {"material":"steel","weight":"1.5kg"}
SCANPREFIX       => END
QUERY            => ROW forge-hammer
QUERY            => END
SHUTDOWN         => BYE
```

## Resumable index build

Start a JSON index over the local protocol.

```console
INDEXSTART by-kind kind
INDEXBUILD by-kind
INDEXSTATUS by-kind
```

`INDEXBUILD` returns `ERR 2` while work remains. `INDEXSTATUS` returns JSON progress.

See the [wire protocol reference](REFERENCE.md#wire-protocol) for command syntax.

## Test status

The suite covers storage, recovery, durability, snapshots, indexes, and the server protocol.

The [CI workflow](.github/workflows/ci.yml) checks formatting, tests, demos, and the production build.

Run the production build locally.

```console
shards build --production
```

## Limitations

- Keys sort by byte value. Index keys sort the same way.
- Values are limited to 4 MB.
- Keys are limited to 4 KB.
- Keys that start with the reserved index prefix are rejected.
- Keys with a NUL byte cannot be indexed.
- JSON index definitions survive a restart.
- Custom index blocks need registration after each restart.
- The server protocol is unencrypted. Use it on localhost only.
- Fast mode cannot detect silent bit rot. It detects torn writes only.
- Group commit needs concurrent writers to share a sync. A single writer
  still syncs once per write.
- Index maintenance reads the previous value of each written key.
- Index creation scans all live rows while holding the database lock.
- Indexers must be deterministic. The same value must give the same keys.
- `compact_levels` merges a whole level at once when
  `level_compaction_work_budget` is zero. A very large level makes a large
  merge.
- `compaction_work_budget` applies to full `compact` calls.
  `level_compaction_work_budget` applies to `compact_levels` merges.
- `start_json_index` builds one configured batch per `build_index` call.
- Queries reject an index until its build reports `ready`.
- Index build CLI commands return exit code 2 while work remains.
- Wire `INDEXBUILD` commands return `ERR 2` while work remains.
- `query` returns exit code 2 when the target index is still building.
- A large index build holds the database lock for each batch.
- No multi-threaded runtime is required. The server uses fibers.
- Release snapshots before you close the database.
- A non-negative iterator limit bounds returned rows without materializing the rest.
- Negative limits mean no limit. Zero limits return no rows.
- A database-level scan, prefix, or query iterator holds a snapshot until you close it.
- A wire scan holds a snapshot until it sends `END` or reaches its limit.
- Wire scan limits must be `-1` or greater.
- Wire index query limits must be `-1` or greater.
- An export destination must not exist.
- Exports copy primary rows and persisted JSON index definitions.
- Custom index blocks are not copied during export.
- A failed export can leave a partial destination.
- Verification does not inspect the active in-memory table.
- Compaction counters reset when a database reopens.
- Write amplification measures table files. It excludes WAL bytes.

## License

Cinderstore is licensed under the Apache License 2.0. See the `LICENSE` file.
