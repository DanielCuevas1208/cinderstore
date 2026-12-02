# Cinderstore

[![CI](https://github.com/DanielCuevas1208/cinderstore/actions/workflows/ci.yml/badge.svg)](https://github.com/DanielCuevas1208/cinderstore/actions/workflows/ci.yml)

Cinderstore is an embeddable key and value store. It is built on a log
structured merge tree. It is written in Crystal and uses only the Crystal
standard library.

The store keeps a write ahead log for durability. It flushes memory to sorted
files. It merges those files during compaction. It recovers all data after a
restart. It serves `get`, `put`, `delete`, `scan`, and `query` over a local socket.

Snapshots give you a consistent view of the store at one instant. A snapshot
never blocks new writes. Release it when you are done.

Secondary indexes map derived keys to primary keys. The store keeps each
index in sync with every write. Query an index to find the primary keys
behind one value.

This is release 0.21.0. It adds resumable level compaction slices.
Operators can bound one level merge and resume after a restart.

Release 0.20.0 added CLI commands for JSON index build progress.
Operators can inspect status, run one batch, and resume after a restart.

Release 0.10 added prefix scans. A prefix scan returns live key/value pairs
whose keys start with the prefix bytes.

Prefix scans return arrays or streaming iterators. They use the existing
ordered merge path. Database iterators own snapshots. Snapshot iterators borrow
snapshots.

Release 0.9 added streaming iterators for primary-key range scans. A scan
iterator reads a snapshot. It yields live key/value pairs one at a time.
You can stop early and close it.

Release 0.8 added streaming iterators for secondary index queries. A query
iterator yields primary keys one at a time. The server streams query results
over the socket.

Release 0.7 added secondary indexes. An index writes into a reserved part
of the log structured merge tree. The write ahead log keeps the index
atomic with the data. Compaction drops stale index entries.

## Features

- Memory table with ordered writes
- Durable write ahead log with CRC32 framing
- Atomic batch writes in one log record
- Group commit that shares one fsync between writers
- Optional checksums for higher write throughput
- Sorted tables with a block index and a bloom filter
- Block cache for fast repeated reads
- Level-based compaction with size targets per level
- Background flush and compaction
- Point-in-time snapshots with consistent reads
- Snapshot iterators that stay valid during writes
- Streaming primary-key range scans
- Streaming primary-key prefix scans
- Streaming primary-key scans over the local protocol
- Secondary indexes with automatic maintenance
- Index creation backfills existing primary rows
- JSON field indexes with durable definitions
- Exact and range queries over an index
- Streaming iterators for exact and range index queries
- Bounded streaming scans and index queries
- Bounded index queries over the local protocol
- Compaction telemetry with per-level bytes and write amplification
- Budgeted full compaction slices with restart recovery
- Budgeted level compaction slices with restart recovery
- Resumable JSON index builds with persisted progress
- CLI commands for index start, status, and build batches
- Query gating until an index build is ready
- Consistent snapshot export to a new database directory
- Crash recovery from the write ahead log
- Read-only storage verification for tables and write ahead logs
- Local TCP server with a line protocol
- Zero runtime dependencies

## Quick start

You need Crystal 1.21 or newer.

```console
crystal spec
crystal run examples/demo.cr
```

Cinderstore has no dependencies. It does not need `shards install`.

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

Run the wire example.

```console
crystal run examples/server_demo.cr
```

## Demo output

The demo loads a product catalog from `fixtures/catalog.csv`. It writes,
scans, flushes, compacts, deletes, snapshots, and reopens a database. It
creates indexes after loading data and queries them. The output is deterministic.
Byte counts change when block or checksum settings change.

```text
== Cinderstore 0.21.0 demo ==

Loaded 24 products from ...\fixtures\catalog.csv
Database directory: ...\cinderstore-demo

1. Writes buffered in the memtable
   entries: 24, memtable bytes: 2990, tables: 0

2. Range scan SKU-0010 to SKU-0020
   SKU-0010  {"name":"Ash Rake Forged","price":14.00,"stock":31}
   SKU-0011  {"name":"Coal Shovel Small","price":19.40,"stock":22}
   SKU-0012  {"name":"Ember Tray Brass","price":52.80,"stock":15}
   SKU-0013  {"name":"Ember Poker Curved","price":17.60,"stock":40}
   SKU-0014  {"name":"Fire Tongs Dining","price":15.90,"stock":35}
   ... (24 rows in the store)

3. Flush memtable to a sorted table
   tables: 1 (l0: 1, l1: 0), entries: 24
   disk bytes: 1653, memtable bytes: 0

4. Delete 4 products, update 2 products, then flush again
   tables: 2 (l0: 2, l1: 0), entries: 30
   disk bytes: 1910, memtable bytes: 0
   The deleted keys still occupy space in the level-0 tables.

5. Compact merges the tables and drops the deleted keys
   tables: 1 (l0: 0, l1: 1), entries: 20
   disk bytes: 1388, memtable bytes: 0
   The store keeps the newest value for each key.

6. Verify deletes and updates after compaction
   get SKU-0003 => nil
   get SKU-0001 => "{\"name\":\"Forge Anvil 45kg\",\"price\":175.00,\"stock\":14}"
   scan count   => 20

7. Snapshot the store for a consistent read
   snapshot rows at creation: 20
   after 2 new writes and 1 delete, then a flush
   live rows: 21, snapshot rows: 20
   live SKU-0001    => nil
   snapshot SKU-0001 => "{\"name\":\"Forge Anvil 45kg\",\"price\":175.00,\"stock\":14}"
   snapshot iterator SKU-0010 to SKU-0016
   SKU-0010, SKU-0011, SKU-0013, SKU-0014, SKU-0015

8. Reopen the database and verify recovery
   rows after restart: 21

9. Leveled compaction keeps each level within its target
   after 5 flushes, level counts: [5]
   after compact_levels:          [0, 0, 1]
   level bytes before -> after:   [<level-0 bytes>] -> [0, 0, <level-2 bytes>]
   compaction tables in -> out:   <input tables> -> <output tables>
   compaction bytes in -> out:    <input bytes> -> <output bytes>
   table write amplification:     <ratio>x
   all 100 rows still readable
   level budget slices: 3, rows: 4
   budgeted compaction resumes after restart
   restart slices: 4, rows after compaction: 5
   deleted budget-01: nil

10. Fast mode skips checksums on new writes
   checksummed: wal 5231 bytes, disk 5692 bytes
   fast mode:   wal 4943 bytes, disk 5548 bytes
   all 72 rows readable after a fast-mode restart

11. Batch writes and group commit
   one batch wrote 24 rows as 1 write operation
   sequence after the batch: 24
   all 24 rows recovered after a restart

   concurrent writes: 200, durability commits: 25
   all 200 rows recovered after a restart

12. Secondary indexes track derived views
   built by-name index in 3 batches (24 rows)
   created and backfilled indexes on price and stock
   query by-name "Ash Rake Forged"  => SKU-0010
   query by-price "14.0"            => SKU-0010
   query by-stock "31"              => SKU-0010
   stock range 20 to 30               => SKU-0004, SKU-0023, SKU-0011, SKU-0003, SKU-0022, SKU-0006
   update SKU-0010 price to 15.50, then flush and compact
   query by-price "14.0"            => (none)
   query by-price "15.5"            => SKU-0010
   delete SKU-0011, then flush and compact
   query by-name "Coal Shovel Small" => (none)

13. Streaming iterators for secondary index queries
   streamed by-price "15.5"            => SKU-0010
   stock range 20 to 30, first 3        => SKU-0004, SKU-0023, SKU-0003
   snapshot stream "Ember Tray Brass"  => SKU-0012
   live query after the delete          => (none)
   reopen and query by-stock "31"    => SKU-0010

14. Streaming primary-key range scans
   primary range SKU-0010 to SKU-0016 => SKU-0010, SKU-0013, SKU-0014, SKU-0015
   snapshot still sees SKU-0010     => SKU-0010, SKU-0013, SKU-0014, SKU-0015

15. Prefix scans group keys
   live prefix SKU-001 => SKU-0013, SKU-0014, SKU-0015

16. Read-only storage verification
   valid: true
   tables checked: 1, WAL files checked: 1
   table entries: 92, WAL records: 1
   bytes checked: <persistent file bytes>

17. Export a consistent snapshot
   exported rows: 22
   reopened export rows: 22

18. Bounded streaming reads
   primary scan limit 3 => 3 rows
   index query limit 2  => 2 rows

Demo complete.
```

Step 7 shows the value of a snapshot. The live store drops SKU-0001 and adds
two products. The snapshot still sees the state before those writes.

Step 9 shows the value of leveled compaction. Five flushes create five
level-0 tables. `compact_levels` merges them into a fresh level-2 table.
The demo also reports input and output bytes for that work.
It then resumes a budgeted merge after several restarts.

Step 10 shows the value of fast mode. It writes the same 72 rows twice. Fast
mode skips the CRC32 on every log record and every table block. Its log is
288 bytes smaller, and its table is 144 bytes smaller. The data still round
trips after a restart.

Step 11 shows the value of batches and group commit. One batch writes 24 rows
in a single log record. Eight writers share one durability sync per round.
They write 200 rows with 25 syncs instead of 200. The store still recovers
every row after a restart.

Step 12 shows the value of secondary indexes. Three JSON indexes cover the
catalog. The name index builds in bounded batches. Queries wait until the
build is ready. A price update moves SKU-0010 between index keys. The store
recovers index maintenance after a restart.

Step 13 shows the value of streaming iterators. An exact query streams its
matches one at a time. A range query stops early after three rows. A
snapshot stream still sees SKU-0012 after a delete removes it. The store
recovers the index after a restart.

Step 14 shows bounded primary-key streaming. The iterator returns live pairs
in key order. The database iterator owns its snapshot until `close`.
The snapshot iterator borrows its snapshot. A delete does not change its view.

Step 15 shows prefix scans. The scan starts at the prefix and stops at its
byte successor. The iterator filters the range when no successor exists.

Step 16 shows storage verification. The check reads every persistent table
and log. It reports corruption and metadata mismatches without repair.

Step 17 shows snapshot export. The export copies live primary rows and JSON index
definitions into a new database. The reopened copy keeps the same row count.

Step 18 shows bounded streams. A primary scan returns three rows, and an index
range returns two rows. Each iterator enforces its limit.

## Wire demo

The wire demo starts a local server, writes two values, reads them, deletes one, and streams bounded reads.

```text
PUT forge-hammer => OK
PUT forge-tongs  => OK
GET forge-hammer => VALUE steel 1.5kg
GET missing      => NOT_FOUND
DEL forge-tongs  => OK
SCANPREFIX       => ROW forge-hammer steel 1.5kg
SCANPREFIX       => END
QUERY            => ROW forge-hammer
QUERY            => END
SHUTDOWN         => BYE
```

## Use the library

Require the library.

```crystal
require "cinderstore"
```

Open a database and use it.

```crystal
db = Cinderstore::DB.new("data/my-store")
db.put("forge-hammer", "steel")
db.get("forge-hammer") # => "steel"
db.delete("forge-hammer")
db.scan("a", "z").each do |key, value|
  puts "#{key} => #{value}"
end
db.close
```

### Export a consistent snapshot

Export copies live primary rows and persisted JSON index definitions into a new
database directory. The source keeps serving reads and writes during the export.

```crystal
rows = db.export("backups/catalog")
puts "exported #{rows} rows"
```

The export reads one snapshot. It streams rows in bounded batches.
The destination must not exist before the call. Custom index blocks are not copied.

### Write a batch

A batch applies many changes at once. All changes succeed together, or none
do. A batch is one write ahead log record. A crash cannot apply half of it.

```crystal
batch = Cinderstore::Batch.new
batch.put("bellows-copper", "in stock")
batch.put("chimney-brush", "sold out")
batch.delete("ash-rake")
db.write(batch)
```

Build a batch in a block.

```crystal
db.write do |b|
  b.put("bellows-copper", "in stock")
  b.delete("ash-rake")
end
```

A later operation in the batch overrides an earlier one. The operations use
consecutive sequence numbers in queue order.

### Read a snapshot

A snapshot is a consistent view at one instant. Take a snapshot, read it,
then release it.

```crystal
snap = db.snapshot
snap.get("forge-hammer") # => "steel"
snap.scan("a", "z").each do |key, value|
  puts "#{key} => #{value}"
end
snap.release
```

The block form releases the snapshot automatically.

```crystal
db.snapshot do |snap|
  count = snap.count
end
```

Iterate a snapshot with a snapshot iterator. The iterator stays valid while
the database keeps writing. Close the iterator before you release the
snapshot.

```crystal
snap = db.snapshot
iter = snap.iter("SKU-0100")
while entry = iter.next?
  process(entry.key, entry.value)
end
iter.close
snap.release
```

Iterate a range with a block.

```crystal
db.each("SKU-0100", "SKU-0200") do |key, value|
  process(key, value)
end
```

### Stream a primary-key range

Stream live pairs from a half-open primary-key range. The iterator yields one
pair at a time.

```crystal
iter = db.scan_iter("SKU-0100", "SKU-0200")
while pair = iter.next?
  process(pair[0], pair[1])
end
iter.close
```

Close a database iterator when you finish. It owns the snapshot it reads.

Snapshot iterators borrow the snapshot. Closing one does not release the
snapshot.

```crystal
db.snapshot do |snap|
  iter = snap.scan_iter("SKU-0100", "SKU-0200")
  iter.each { |key, value| process(key, value) }
  iter.close
end
```

### Scan a key prefix

Read every live key that starts with a prefix.

```crystal
pairs = db.scan_prefix("SKU-001")
pairs.each { |key, value| process(key, value) }
```

Stream a prefix when the result can grow.

```crystal
iter = db.scan_prefix_iter("SKU-001")
iter.each { |key, value| process(key, value) }
iter.close
```

An empty prefix reads every live key. A negative limit means no limit.

### Use a secondary index

Create an index with an extractor. The block gets the primary key and its
value. It returns the index keys for that value.

```crystal
db.create_index("by-builder") do |key, value|
  [extract_builder(value)]
end
```

For JSON values, index one field with a name and a field name. A scalar
field yields one index key. An array field yields one key per element.

```crystal
db.create_json_index("by-price", "price")
db.create_json_index("by-name", "name")
```

Every put and delete updates each index. A value change moves its primary
key between index keys. A delete removes the key from every index.

Index creation scans existing primary rows. JSON index definitions persist in
the manifest and restore maintenance after a restart.

Build a JSON index in bounded batches when backfill must yield between calls.

```crystal
config = Cinderstore::DB::Config.new
config.index_build_batch_size = 100
db = Cinderstore::DB.new("data/catalog", config)
status = db.start_json_index("by-name", "name")
until status.ready?
  status = db.build_index("by-name")
  puts status
end
```

The build stores its cursor in `MANIFEST`. New writes update the index during
the build. Queries raise `IndexNotReadyError` until `ready?` returns true.
Reopen the database and call `build_index` to resume an unfinished build.

Find the primary keys behind one index key.

```crystal
db.query("by-price", "14.0") # => ["SKU-0010"]
```

Find the primary keys behind a range of index keys. The range is
`[start, finish)`.

```crystal
db.query_range("by-price", "10", "20") # => ["SKU-0022", "SKU-0010"]
```

Query a snapshot for a consistent result.

```crystal
db.snapshot do |snap|
  snap.query("by-name", "Ash Rake Forged")
end
```

A query reads the stored index entries. It works without a registered
index in the current process. Index keys sort by byte value, like primary
keys.

### Stream the matches of a query

Stream the matches of an exact query. Each call to `next?` returns the
next primary key. Call `close` when you are done.

```crystal
iter = db.query_iter("by-price", "15.5")
while key = iter.next?
  process(key)
end
iter.close
```

The iterator reads a snapshot it owns. It stays consistent while the store
keeps writing. Closing it releases the snapshot.

Stream a range the same way. The range is `[start, finish)`.

```crystal
iter = db.query_range_iter("by-stock", "20", "30")
iter.each { |key| process(key) }
iter.close
```

A snapshot exposes the same iterators. Close a snapshot iterator before
you release the snapshot. Closing it never releases the snapshot.

```crystal
db.snapshot do |snap|
  snap.query_iter("by-name", "Ash Rake Forged").each { |key| process(key) }
  snap.query_range_iter("by-price", "10", "20").each { |key| process(key) }
end
```

Streaming avoids building a result array. A large query keeps a small
memory footprint. You can stop reading at any time.

### Bound a stream

Pass a non-negative `limit` to bound a streaming scan or index query.

```crystal
scan = db.scan_iter("SKU-0100", nil, 100)
scan.each { |key, value| process(key, value) }
scan.close

matches = db.query_range_iter("by-stock", "20", "40", 25)
matches.each { |key| process(key) }
matches.close
```

The bound applies to database and snapshot iterators. Zero returns no rows.
Negative values mean no limit. The CLI passes `--limit` to the same path.

Flush and compact explicitly.

```crystal
db.flush    # Move the memtable into a table.
db.compact  # Merge all tables into level 1.
```

`compact` merges every table in one pass. It drops stale data. For a growing
store, run `compact_levels` instead. It merges one level at a time, so each
pass touches only two levels. It returns true when any table moved.

```crystal
moved = db.compact_levels
```

### Verify storage

Check persistent files without changing them.

```crystal
report = db.verify
raise "storage check failed" unless report.valid?
puts report
```

The report checks table blocks, bloom filters, WAL records, and manifest
metadata. It returns errors instead of changing files.

Use `DB.verify("data")` when the database is closed. This form does not open,
recover, or remove files.

## Command line tool

The tool uses a database directory. The default directory is
`cinderstore-data`.

Write a value.

```console
bin/cinderstore put --key forge-hammer --value steel
```

Read a value.

```console
bin/cinderstore get --key forge-hammer
```

Delete a key.

```console
bin/cinderstore del --key forge-hammer
```

Scan a range.

```console
bin/cinderstore scan --start a --finish z --limit 100
```

Scan a key prefix.

```console
bin/cinderstore scan --prefix SKU-001 --limit 10
```

Query a secondary index.

```console
bin/cinderstore query --index by-price --key 14.0
```

Start a resumable JSON index build.

```console
bin/cinderstore index-start --index by-name --field name --batch-size 100
```

Show persisted build progress as one JSON line.

```console
bin/cinderstore index-status --index by-name
```

Run one build batch. Exit code 2 means the index is still building.

```console
bin/cinderstore index-build --index by-name --batch-size 100
echo $?
```

Query an index range.

```console
bin/cinderstore query --index by-stock --start 20 --finish 30
```

Show counters.

```console
bin/cinderstore stats
```

Verify persistent files.

```console
bin/cinderstore verify --db data
```

Export a consistent snapshot.

```console
bin/cinderstore export --db data --output backups/catalog
```

Start the local server.

```console
bin/cinderstore server --db data --port 7654
```

Start the server with JSON field indexes.

```console
bin/cinderstore server --db data --port 7654 --index by-price:price
```

Run the server in fast mode.

```console
bin/cinderstore server --db data --port 7654 --no-checksums
```

Run `bin/cinderstore help` for the full list of commands.

## Wire protocol

The server listens on `127.0.0.1:7654` by default. Commands are lines of
text. A command ends with a newline. Keys must not contain spaces or
newlines. Values must not contain newlines.

| Command | Meaning |
| --- | --- |
| `SCANPREFIX prefix limit` | List keys with a prefix |
| `PUT key value` | Write a value |
| `GET key` | Read a value |
| `DEL key` | Delete a key |
| `SCAN start finish limit` | List a range |
| `QUERY index index_key [limit]` | Query one index key |
| `QUERYRANGE index start finish [limit]` | Query an index range |
| `STATS` | Show counters |
| `PING` | Check the server |
| `FLUSH` | Flush the memtable |
| `COMPACT` | Compact the tables |
| `SHUTDOWN` | Stop the server |

The server returns one response line or one streamed response.

- `OK` for a successful write
- `VALUE value` for a read
- `NOT_FOUND` for a missing key
- `ROW key value` for each scan result, then `END`
- `ROW key` for each index query result, then `END`
- `STATS {...}` for the counters
- `ERR message` for an error

A `SCAN` command streams live key/value pairs in `[start, finish)`. A
`SCANPREFIX` command streams live pairs whose keys start with `prefix`.
A missing limit returns all rows. A zero limit returns no rows.

`QUERY` and `QUERYRANGE` stream primary keys. The server writes each row
as the iterator produces it, then writes `END`. Their limits use the same
rules as scan limits.

Use a tool such as `nc` or the included example client.

```console
printf "PUT forge-hammer steel\nGET forge-hammer\n" | nc 127.0.0.1 7654
```

## Architecture

The database stores data in a single directory. The directory contains a
manifest, one write ahead log, and sorted tables.

### Write path

A write goes to two places at once.

1. Append the entry to the write ahead log.
2. Insert the entry into the memory table.

The default mode syncs each commit group. Concurrent writers share one
group, so one fsync makes several writes durable. Set `sync_writes` to
`false` for faster, less durable writes. Set `checksums` to `false` to skip
the CRC32 on new data.

A batch follows the same path. Its entries become one log record. Group
commit still applies, so a batch waits for the same shared fsync.

A secondary index rides the same path. A write that changes an index appends
one batch record. The record holds the primary entry and its index entries.
The log keeps them atomic. A crash drops the whole record or nothing.

### Flush

When the memory table grows past its limit, the database freezes it. A new
memory table starts. A background task writes the frozen table to a sorted
file. The old log is deleted only after the file is durable.

### Compaction

Tables live in levels. Level 0 holds new flushes. Its tables may overlap.
Deeper levels hold merged tables. Tables in one level never overlap each
other.

Each level has a size target. The target grows by `level_ratio` for every
deeper level. Level 0 has no size target. It compacts by table count instead.

Compaction works one level at a time. Level 0 compacts when it holds enough
tables. A deeper level compacts when it holds more bytes than its target.
The merge reads that level and the overlapping tables in the next level. It
writes fresh tables into the next level.

A tombstone stays in the merged output until the deepest level. It must stay,
because a deeper table may hold an older copy that the tombstone hides. At
the deepest level, all older copies are gone, so the tombstone can drop.

The `compact` call merges every level in one pass. The `compact_levels` call
merges one level at a time. The background task uses `compact_levels`.

`DB#stats` reports current bytes for every level. It also reports cumulative
compaction input and output tables, entries, and bytes.

`logical_write_bytes` counts primary key and value bytes from `put` and `write`.
It counts primary key bytes from `delete`. Index entries are excluded.

`flush_bytes_written` counts table bytes created by flushes. `table_bytes_written`
adds compaction output bytes. `write_amplification` divides that total by
`logical_write_bytes`. It excludes WAL bytes and returns zero before any user write.

Compaction counters cover completed work during the current database process.
Reopening the database starts a new counter window.

Compaction keeps a table file on disk while a snapshot references it. The
file is deleted only after the last snapshot releases it.

Set `Config#compaction_work_budget` to a positive key count to bound one
full `compact` call. Each call writes complete output tables and stores a
resume key in the manifest. A restart resumes the marker. Source tables stay
live until the final slice swaps the output into level 1. A value of zero
keeps the original one-pass behavior. `compact_levels` keeps its level-aware
behavior unless it resumes an existing budgeted full compaction.

Set `Config#level_compaction_work_budget` to a positive key count to bound
one `compact_levels` merge. The manifest stores the source level, overlap
tables, resume key, and tombstone rule. `level_compaction_pending?` reports
unfinished work. A value of zero keeps whole-level merges.

### Wire reads

Each scan command opens one database iterator. The iterator owns one snapshot.
The server writes each row as soon as the iterator returns it.

A limit stops the iterator early. The server closes the iterator after END.

### Snapshots

A snapshot is an immutable view of the store at one instant. Creation copies
the active memory table and takes a reference to each table file.

Writes, flushes, and compactions after the snapshot do not change what the
snapshot sees. The snapshot reads the table files it holds, so compaction
can replace those files without breaking the snapshot.

Snapshots never block writes. Reads over a snapshot use the same merge path
as normal reads. Release a snapshot when you are done with it.

### Primary-key scans

A primary-key scan uses this merge path. It yields live pairs in key order.
A database-level scan owns its snapshot. A snapshot-level scan borrows its
snapshot.

### Secondary indexes

An index entry is an ordinary entry in a reserved key namespace. The entry
key holds the index name, the index key, and the primary key. The namespace
uses the NUL byte, so it sorts before every user key.

The store maintains each index during a write. It reads the previous value
of the primary key. It runs the extractor on the old and the new value. A
new index key becomes a live entry. A removed index key becomes a tombstone.

The write ahead log keeps the primary entry and the index entries in one
batch record. Recovery restores both together. A newer tombstone supersedes
a stale entry, exactly as it does for primary keys. Compaction drops the
stale entries.

Creating an index scans current primary rows. Missing associations become live
entries. Stale associations become tombstones.

JSON definitions live in the manifest. Reopening restores their indexers.
Custom extractors remain process-local.

A query scans the index range in the merge path. It returns primary keys in
index key order, then primary key order. User reads never see the index
namespace. Scans, snapshots, and counters skip it.

### Exports

An export opens one snapshot before it reads any rows.
The snapshot keeps table files alive during compaction.
The exporter streams primary rows into bounded write batches.
The destination contains primary rows and persisted JSON index definitions.

### Read path

A read merges the memory table, any frozen table, and all sorted tables. The
merge yields the newest entry for each key. The bloom filter lets a reader
skip a table that cannot contain the key. The block cache holds decoded
blocks so repeated reads avoid disk.

### Recovery

On open, the database replays the write ahead log into the memory table.
Recovery is idempotent. A torn tail is detected by its CRC32 and skipped.
The manifest lists every table. Orphan files from a crash are removed.

### Verification

`DB#verify` waits for a flush, then blocks writes during the check. It uses
fresh readers, so cached blocks do not hide file corruption. Fast-mode files
still allow layout checks, but they cannot expose silent bit rot.

The check compares each table with its manifest entry. It verifies every WAL
record and checksum. The CLI returns exit code 1 when the report is invalid.

## On-disk format

Tables use a compact binary format.

- Data blocks hold serialized entries.
- A block index maps the first key of each block to its offset.
- A bloom filter covers every key in the table.
- A footer stores offsets, a version, a flag, and a CRC32.
- Each block carries a CRC32 unless the flag turns it off.

The write ahead log starts with a header. The header holds a magic value and
a flag byte. The flag says whether records carry checksums and a kind byte.
The kind byte marks a single entry or a batch. The reader detects both
settings from the file itself.

Files from earlier releases have no header, or no kind byte. Their records
always carry checksums. The reader handles every layout, so an upgrade does
not lose data.

Sequence numbers make versions unique. They are per-write and never reused.

Index entries use a reserved key namespace inside the tables. The manifest
records how many index entries each table holds. Counters use this number
to hide the internal entries.

## Configuration

Tune the database with `Cinderstore::DB::Config`.

```crystal
config = Cinderstore::DB::Config.new
config.block_size = 4096
config.memtable_limit = 4_i64 * 1024 * 1024
config.bloom_fpp = 0.01
config.cache_blocks = 512
config.sync_writes = true
config.checksums = true
config.l0_compact_threshold = 4
config.compact_on_flush = true
config.max_levels = 7
config.level_ratio = 10.0
config.index_build_batch_size = 256
db = Cinderstore::DB.new("data", config)
```

`max_levels` caps the number of levels. `level_ratio` sets how much data a
deeper level may hold. A higher ratio compacts less often. Level L holds up
to `memtable_limit * level_ratio ** L` bytes.

`checksums` controls new writes. Set it to `false` to skip CRC32 checksums.
This raises write throughput and shrinks each log record by four bytes. Each
table block also saves four bytes. The reader still verifies files that
carry checksums. Use fast mode for ephemeral data or data you can rebuild.

`sync_writes` controls durability. When it is `true`, writers share commit
groups and wait for one shared fsync. A single sequential writer still syncs
once per write. When it is `false`, writes never fsync and return at once.

`index_build_batch_size` bounds primary rows processed by one `build_index`
call. A larger value reduces calls and holds the database lock longer.

## Project layout

```text
src/cinderstore.cr       Library entry point
src/cinderstore/         Core components
src/cinderstore/batch.cr Atomic batch writes
src/cinderstore/commit_group.cr  Shared durability syncs
src/cinderstore/index.cr Secondary index namespace
src/cinderstore/index_query.cr  Streaming index query iterators
src/cinderstore/scan_iter.cr    Streaming primary-key range and prefix iterators
src/cinderstore/util.cr    Prefix range upper bounds
src/cinderstore/snapshot.cr  Point-in-time snapshot support
src/cinderstore/manifest.cr  Durable tables and JSON index definitions
src/cli.cr               Command line entry point
src/cinderstore/cli.cr   Command line tool
examples/demo.cr         Library walkthrough
examples/server_demo.cr  Wire protocol walkthrough
fixtures/catalog.csv     Sample product catalog
ROADMAP.md               Milestone status and verification commands
spec/export_spec.cr      Export and flush regression tests
spec/compaction_budget_spec.cr  Restartable compaction tests
spec/index_build_progress_spec.cr  Resumable index build tests
spec/index_build_cli_spec.cr  Index build CLI tests
spec/limits_spec.cr      Bounded iterator regression tests
spec/                    Test suite
```

## Test status

The suite runs with `crystal spec`. It covers storage, recovery, durability,
snapshots, indexes, and the server protocol. Index build tests cover persisted
cursors, query gating, restarts, and concurrent writes.

The CI workflow runs on GitHub Actions for Windows and Ubuntu. It checks
formatting, runs the suite, runs both demos, and builds the binary.

Local validation for this release:

- Formatting passed with `crystal tool format --check`.
- `crystal spec` passed on Windows with 216 examples.
- `shards build --production` passed on Windows.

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

## Roadmap

See [ROADMAP.md](ROADMAP.md) for milestone status, acceptance criteria, and
verification commands.

## License

Cinderstore is licensed under the Apache License 2.0. See the `LICENSE` file.
