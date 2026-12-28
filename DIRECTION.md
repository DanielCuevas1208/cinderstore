# Cinderstore development plan

Make durability claims testable. Let a reader reproduce a crash and inspect the recovered database before pursuing throughput.

**Design reference** · [RocksDB stress testing](https://github.com/meta/rocksdb/wiki/Stress-test)

These are proposed milestones. Each stage includes a check that demonstrates the result.

## Next · Crash matrix

Add repeatable failpoints around log sync, table installation and manifest replacement. Document the acknowledgement boundary.

**Acceptance check** · Kill and reopen a test process at each boundary. Compare acknowledged keys and tombstones against a reference map.

## Then · Storage inspector

Show live tables, index progress and compaction debt in a read-only command.

**Acceptance check** · Inspect a fixed database before and after compaction. File hashes must stay unchanged during inspection.

## Later · Workload report

Benchmark read-heavy, write-heavy and mixed loads with fixed seeds and a recorded machine profile.

**Acceptance check** · Publish raw samples, p50 and p99 latency, bytes written and recovery time. Separate cold and warm runs.

[Back to the README](README.md)
