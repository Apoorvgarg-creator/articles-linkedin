# ClickHouse system logs: the diary that was 360 times bigger than the data

Companion repo for Production Stories, Issue #14 (`article.md`).
Author's production numbers: 50.7 GB compressed (745 GB uncompressed) on disk, of which the real data was 0.14 GB compressed (0.5 GB uncompressed). Nearly all of the rest was ClickHouse's own system logs; `text_log` was the largest single table at 4.1 GB compressed. 50.7 / 0.14 = about 360.
Those numbers are the author's measurements. Everything else here was run on real ClickHouse servers; see `SOURCES.md` for how each claim was checked.

## Results up front (all captured in `demo/output/`)
| Finding | Where |
|---|---|
| Stock config: only 5 small logs ship with a TTL on 26.8 (processors_profile_log, asynchronous_insert_log, blob_storage_log, aggregated_zookeeper_log, zookeeper_connection_log). query_log, text_log, trace_log, metric_log, asynchronous_metric_log and part_log have none. | `run-26.8.txt` step 2 |
| An idle server still writes its diary: 120 idle seconds on 26.8 added 38,607 rows to asynchronous_metric_log, 2,586 to trace_log, 1,797 to text_log. | `run-26.8.txt` step 3 |
| A TTL deletes during merges, not on the clock. With a 20-second demo TTL, 387 of 636 rows were expired but still present; after `OPTIMIZE ... FINAL` 0 of 249 were. Default `merge_with_ttl_timeout` = 14400 s. | `run-26.8.txt` step 4 |
| Adding the TTL config renames each changed log to `<name>_0`. The old copy keeps its rows and has no TTL. | `run-26.8.txt` step 5, `version-matrix.txt` |
| On 26.8 and 26.11 the old copy is `table_readonly`: `TRUNCATE` fails with Code 774 `TABLE_IS_PERMANENTLY_READ_ONLY`, `DROP TABLE ... SYNC` works. On 24.3, 24.8 and 25.8 `TRUNCATE` works. | `run-26.8.txt` step 6, `version-matrix.txt` |
| `ALTER TABLE system.text_log MODIFY TTL ...` works until the next restart, then the live table has no TTL again and the ALTERed table becomes `text_log_0`. Same on 25.8 and 26.8. | `alter-ttl-lost-*.txt` |
| ClickHouse runs fine with every log section removed (23 sections on 26.8): insert, select, merge, mutation, `SYSTEM FLUSH LOGS` all worked, 0 flush errors. | `run-26.8.txt` step 8 |
| Removing a section does not drop the table; it stays frozen on disk. | `run-26.8.txt` step 8 |
| Emptying query_log loses the two answers you need after an incident: which queries failed, which cost the most. | `run-26.8.txt` step 7 |
| `text_log` level `information` instead of the stock `trace`: 20,108 rows (384.91 KiB compressed) -> 116 rows (16.58 KiB), same workload. | `text-log-level-26.8.txt` |
| The built-in dashboard reads metric_log and asynchronous_metric_log: 19 charts on Overview, 14 + 5. Without metric_log its SQL fails (Code 636). | `dashboard-queries-26.8.txt`, `run-26.8.txt` step 8 |
| Grafana plugin v4.25.0: Query Analysis reads `system.query_log` in 11 of 11 panel queries. Data Analysis and Cluster Analysis read only live system tables (no `*_log`). The Advanced Monitoring dashboard reads `metric_log` (34 queries) and `asynchronous_metric_log` (12) through `merge()`. | `grafana-dashboards.txt` |
| Prometheus endpoint with EVERY log table switched off: still served 9,375 lines (`ClickHouseProfileEvents_Query`, `ClickHouseAsyncMetrics_Uptime`, ...). With the logs off, Grafana's Query Analysis count query fails (Code 60) and the built-in-dashboard style query fails (Code 636); `system.parts` queries (Data Analysis) still work. | `monitoring-without-logs-26.8.txt` |
| A literal in a query lands in `query_log` and `text_log` (an email). With `query_masking_rules` in config it is stored masked in both. | `personal-data-in-logs-26.8.txt` |
| Anyone with the TRUNCATE grant can erase `system.query_log`. A user with only SELECT gets ACCESS_DENIED. System logs are ordinary tables, not write-once storage. | `who-can-delete-26.8.txt` |
| Archive 1, one-shot copy: `INSERT INTO FUNCTION s3(...) SELECT ... FROM system.query_log` to a Parquet object, read back with `s3()` (S3-compatible mock server, not real AWS). | `archive-s3-26.8.txt` A1-A3 |
| Archive 2, `TTL ... TO VOLUME 'cold'` in the log section's `<ttl>` plus `<storage_policy>`: accepted; after the 20-second demo TTL both parts sat on the S3 disk, 30 of 30 test queries still readable from `system.query_log`. | `archive-tier-26.8.txt` |
| Archive 3, materialized view `system.query_log -> archive.query_log`: the view fires (20 of 20), the archive survives `TRUNCATE` of the log. After a config-change rotation (log renamed to `query_log_0`) the view stayed on the OLD table on 26.8.54.12 (archive got 0 of 20 new rows). On 24.3, 24.8, 25.8 and 26.11 it followed the live table (20 of 20). | `archive-mv-*.txt` |
| A materialized view whose target is a dead S3 endpoint: on 26.8 `SYSTEM FLUSH LOGS` hit its 180 s timeout and 0 of 20 test queries appeared in `system.query_log`. A healthy S3 target: 20 of 20. | `archive-s3-26.8.txt` B1-B2 |
| Scale caveat: this demo ran for minutes. After ~30 seconds the logs were 1.09 MiB against 12.87 MiB of app data. The diary only wins because it keeps growing and the data does not. | `run-26.8.txt` step 2 |

## Quick start
You need a ClickHouse binary (not Docker; no Docker was available when this was built, so no compose file is claimed).
```bash
# 1. Get a binary and that version's stock config (any version; shown for 26.8.54.12). Keep it all in /tmp.
mkdir -p /tmp/ch/ver /tmp/ch/stock/26.8 && cd /tmp/ch/ver
curl -sSL -o c.tgz https://github.com/ClickHouse/ClickHouse/releases/download/v26.8.54.12-lts/clickhouse-common-static-26.8.54.12-amd64.tgz
tar xzf c.tgz && ln -sf "$PWD"/clickhouse-common-static-*/usr/bin/clickhouse bin-26.8
for f in config.xml users.xml; do curl -sSL -o /tmp/ch/stock/26.8/$f https://raw.githubusercontent.com/ClickHouse/ClickHouse/v26.8.54.12-lts/programs/server/$f; done
# 2. Run the full demo (about 6 minutes; scratch data goes to /tmp/ch-logs-demo/26.8)
BIN=/tmp/ch/ver/bin-26.8 STOCK=/tmp/ch/stock/26.8 VER=26.8 demo/run-demo.sh
```
Archive and who-reads-it scripts (added after the first draft): `demo/archive-mv.sh`, `demo/archive-s3.sh`, `demo/archive-tier.sh`, `demo/monitoring-without-logs.sh`, `demo/personal-data-in-logs.sh`, `demo/who-can-delete.sh`. The S3 ones need a local S3-compatible server on 127.0.0.1:19500 with buckets `audit` and `coldtier` (I used `moto_server`; MinIO's download was gone). Credentials in them are dummy.
Other scripts: `demo/version-matrix.sh` (same checks on several versions), `demo/alter-ttl-lost.sh`, `demo/text-log-level.sh`, `demo/dashboard-queries.sh`, `demo/defaults-by-version.sh` (clickhouse-local only).
Each needs `BIN`, `STOCK`, `VER` (see the header of each script). The demo server listens on 127.0.0.1:19000 / 18123 only.

## Files
| Path | What |
|---|---|
| `sql/01_size_audit.sql` | Size by table, active parts only. Run this first on your server. |
| `sql/02_system_vs_app.sql` | The diary against your data, one row each. |
| `sql/03_rotated_copies.sql` | Lists `<name>_N` old copies. |
| `sql/04_ttl_status.sql` | Which system log tables have a TTL. |
| `sql/05_log_tables_present.sql` | Which log tables this server writes. |
| `sql/06_cleanup_rotated.sql` | Prints the `DROP TABLE` statements for old copies. Read them before you run them. |
| `sql/07_what_i_would_lose.sql` | The two questions query_log answers after an incident. |
| `config.d/10-ttl-system-logs.xml` | TTL for seven logs. Drop in `config.d/`, restart. |
| `config.d/20-text-log-level.xml` | Optional: text_log at `information`. |
| `config.d/90-disable-noisy-logs.xml` | Optional: turns off trace_log and text_log. Numbered 90 so it sorts after the TTL file. |
| `demo/` | Scripts and captured output. |
| `diagrams/` | Four hand-drawn PNGs used in the article (the fourth is the who-reads-it decision guide). |

## Why the logs exist, what you lose, what to do
The logs are the server's memory of itself. The docs say "It is safe to truncate or drop this table at any time" on the pages for the tables below. ClickHouse does not need them to run (shown in step 8). What you lose is history.

| Table | What it records | If you delete or disable it | Typical choice (judgment, not docs; depends on who reads it, see the decision guide) |
|---|---|---|---|
| `query_log` | Every query: start, duration, errors, resources. Not results. Docs: do not turn it off, "information in this table is important for solving issues". | No answer to "what failed yesterday" or "what was slow". ClickHouse Cloud's Query insights page reads it. | Keep. Longest TTL (30 days). |
| `text_log` | The server's own log messages. Stock level is `trace`. Biggest table in the author's case. | No server messages in SQL. Files on disk are separate (`logger` section). | Shorten (7 days) and consider level `information`. |
| `trace_log` | Stack traces from the sampling profiler. From 25.10 a global profiler also samples every server thread every 10 s. | No flame graphs or "where did the CPU go" for the window. | Shorten (7 days). |
| `metric_log` | History of system.metrics and system.events. | Built-in `/dashboard` charts lose their data; its query fails if the table is gone. | Shorten (14 days). |
| `asynchronous_metric_log` | History of machine-level metrics, once a second by default. | Same dashboard effect; no CPU/memory history. | Shorten (14 days). |
| `part_log` | New parts, merges, mutations, downloads, removals. Merge and mutation failures are found here, not in query_log. | Harder to debug "too many parts" and failed merges. | Shorten (14 days). |
| `error_log` | History of system.errors. Tiny. | Lose error-count history. | Keep (30 days). |
| `processors_profile_log` | Per-processor pipeline profile. Ships with a 30 day TTL on recent versions. | Lose deep per-query profiling. | Leave the default. |
| `query_thread_log`, `query_views_log` | Thread and view details per query. Present in the stock config; `query_thread_log` stayed empty in the demo because `log_query_threads` defaults to 0 on 26.8. | Nothing unless you turned them on. | Leave alone. |
| `session_log` | Logins and logouts. Off in the default config. | It is audit data. | Do not touch if you enabled it for security. |
| `crash_log` | Stack traces of fatal errors. The docs say the table is created only when a fatal error occurs; on 26.8 an empty one already existed in the demo. | You lose the crash evidence. | Keep. |

Turning a log off (`config.d/90-disable-noisy-logs.xml`) is the last resort: you lose it for the next incident too, and the existing table stays on disk until you drop it.

## Decision guide: who reads these logs?
There is no single right answer. Find your reader first.
| Who reads it | What to do |
|---|---|
| Only people debugging incidents | A short TTL on the big tables (query_log longest, text_log and trace_log shortest). |
| A dashboard (Grafana plugin, ClickHouse Cloud Query insights, the built-in `/dashboard`) | Keep the tables the charts read (`query_log`; `metric_log` and `asynchronous_metric_log` for the Advanced dashboards) with a TTL at least as long as the longest time range you view. |
| An auditor, or a written retention policy | Archive first (bucket export, cold-disk TTL, or a materialized view), then put a TTL on the local copy. Check that the archive still fills after every upgrade or config change. |
| Nobody | Switch the log off by removing its config section. The old table stays on disk until you drop it. |

## Compliance notes (retention is set by your policy or framework, not by ClickHouse)
Details and links are in `SOURCES.md` section H. Short version:
- **SOC 2 (AICPA 2017 Trust Services Criteria):** no fixed retention period for logs. CC7.2 (monitor system components for anomalies) and CC7.3 (evaluate security events) ask for detection and response. Retention wording appears only for confidentiality and privacy (set a period by policy; keep personal information no longer than necessary, P4.2). A Type 2 report tests that controls operated effectively throughout a period.
- **PCI DSS 4.0.1, requirement 10.5.1:** audit log history for at least 12 months, the most recent 3 months immediately available for analysis (this was 10.7 in v3.2.1). Methods named for "immediately available": online, archived, or restored quickly from backup.
- **HIPAA:** 164.312(b) requires mechanisms that record and examine activity in systems with ePHI; no period for the logs themselves. 164.316(b)(2)(i): 6 years for the required documentation. Whether raw logs count as that documentation is not stated in the text.
- **ISO/IEC 27001:2022 Annex A 8.15:** logs must be produced, stored, protected and analysed. No retention period in the control wording (the standard is paywalled; wording checked in secondary sources).
- **GDPR Art. 5(1)(c) and (e):** data minimisation and storage limitation. Query text can hold personal data (demo above), so a longer retention is also a liability.
- **SOX:** I found no rule that sets retention for database system logs. 17 CFR 210.2-06 sets seven years for an auditor's own audit and review records; it is not a rule for your logs.
- **Are ClickHouse logs an audit trail?** ClickHouse Cloud's docs call `session_log` + `query_log` its "security relevant logs" and keep them about 30 days by default; for longer, export them or use a materialized view. On self-managed servers `session_log` is off in the default config. The tables are mutable by anyone with the right grants (demo above).
- Not legal advice. Ask your auditor which logs are in scope.

## Gotchas, each proven by a run
1. **Files in `config.d` merge in lexicographic order.** My first disable file sorted before the TTL file; the later file put the sections back and nothing was disabled. Hence the `10-` and `90-` prefixes.
2. **A section for a log that your version does not ship turns that log on.** On 24.3 listing `<text_log>` created text_log. `text_log` is on by default from 24.8.
3. **A changed definition renames the old table.** Every change to TTL, partition or engine, and some upgrades, leaves `<name>_N` behind. Your TTL never touches it. (On 26.8 an old copy that already had a TTL stays writable and its expired rows still go away on merges, as SystemLog.cpp comments say. Not run.)
4. **`TRUNCATE` on an old copy fails from 26.7.** Use `DROP TABLE ... SYNC`.
5. **Dropping old copies also drops that history** from `merge('system', '^query_log')` style queries, which the built-in dashboard uses.
6. **Tables over `max_table_size_to_drop` (default 50 GB) need `SETTINGS max_table_size_to_drop = 0`** on the `DROP`/`TRUNCATE`. Not triggered here.
7. **The global `<system_tables>` section is 26.10 or newer.** 26.8 refuses to start with it. 24.3, 24.8 and 25.8 start but ignore it. 26.11.9.22 applies it.
8. **`ttl` plus `engine` in one log section makes the server exit** (docs and source; not run).
9. **A materialized view on a system log can stay on the renamed old table** after rotation (26.8.54.12 in my run; not on 24.3, 24.8, 25.8, 26.11). Check `system.tables.dependencies_table` after every upgrade.
10. **A broken archive target can cost you the local log.** Dead S3 endpoint behind a materialized view: 0 of 20 queries logged locally (26.8).

## Versions (what was actually run)
| Version | text_log in stock config | global profiler default | old copy after config change | `<system_tables>` |
|---|---|---|---|---|
| 24.3.18.7 | no (a `<text_log>` section turns it on) | setting absent | writable, TRUNCATE works | ignored |
| 24.8.14.39 | yes | setting present, 0 (off) | writable | ignored |
| 25.8.33.6 | yes | setting present, 0 (off) | writable | ignored |
| 25.9.2.1 | not run | 0 (off) | not run | not run |
| 25.10.1.3832 | not run | 10 s | not run | not run |
| 26.8.54.12 | yes | 10 s | read-only, TRUNCATE fails | refused (server will not start) |
| 26.11.9.22 | yes | 10 s | read-only, TRUNCATE fails | works, TTL applied |
Rows marked "not run" were read from `clickhouse-local` only (global profiler) or not tested at all.

## Docs versus code
- The overview page lists eight MergeTree log tables (metric_log, query_log, query_thread_log, trace_log, part_log, crash_log, text_log, backup_log). A stock 26.8 config has 23 log sections.
- The overview and query_log pages say growth is unlimited. True for the big logs, but five small ones ship a default TTL in the code and ran with one on 26.8.
- The crash_log page says the table does not exist by default. On 26.8 `crash_log` was listed (empty) after a normal run (`run-26.8.txt` step 5).
- `system_tables` appears in the current docs but 26.8 rejects it; it arrived in 26.10.

## Limits
Single-node servers only. No replicated tables, no cluster, no ClickHouse Cloud, no real AWS S3 (the archive tests used a local S3-compatible mock) (nothing was run there; its docs say the log tables live in object storage and belong to one node each). One machine, short workloads. The retention numbers in `config.d/10-ttl-system-logs.xml` are my starting points, not ClickHouse recommendations. The author's real per-table breakdown is not known here.
