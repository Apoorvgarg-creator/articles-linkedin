# SOURCES and fact list

Every claim in `article.md` and `README.md` is listed here with where it comes from.
"RAN" means I ran it on a real ClickHouse server for this issue; the captured output is in `demo/output/`.
Binaries used: official release builds 24.3.18.7, 24.8.14.39, 25.8.33.6, 25.9.2.1, 25.10.1.3832, 26.8.54.12, 26.11.9.22
(GitHub release assets, `clickhouse-common-static-<version>-amd64.tgz`). Stock `config.xml` for each version was taken from the
ClickHouse repo at that release tag (`programs/server/config.xml`).

## A. Numbers from the author's production server (given, not re-measured here)
| # | Claim | Source |
|---|---|---|
| A1 | 50.7 GB compressed, 745 GB uncompressed in total | Author's measurement (system.parts, active parts) |
| A2 | text_log is the largest single table, 4.1 GB compressed | Author's measurement |
| A3 | Real data is 0.14 GB compressed, 0.5 GB uncompressed, almost all in default.events | Author's measurement |
| A4 | 50.7 / 0.14 = 362; (50.7 - 0.14) / 0.14 = 361 -> "about 360 times" | Arithmetic, re-run with python3 |
| A5 | 50.7 / 4.1 = 12.4, so if no table is bigger than 4.1 GB the 50.7 GB is spread over at least 13 tables | Arithmetic. Assumes "text_log is the largest" means largest table. The per-table breakdown is NOT known and is not stated anywhere. |

## B. What the log tables are, and what is on by default
| # | Claim | Sources | Status |
|---|---|---|---|
| B1 | System log tables (query_log, text_log, trace_log, part_log, metric_log, ...) are MergeTree tables stored on disk | https://clickhouse.com/docs/operations/system-tables/overview | docs + RAN (SHOW CREATE / engine_full) |
| B2 | A section for a log in the server config is what turns that log on; no section, no table | docs (overview, "System log tables can be customized by ... config"); RAN: removing sections stopped writes (run-26.8.txt step 8); on 24.3 adding a `<text_log>` section created text_log (version-matrix.txt) | docs + RAN |
| B3 | Log tables are created at first write, not at server start | RAN: step 1 of run-26.8.txt shows none right after start. Docs: "If you remove a table from a filesystem, the ClickHouse server creates the empty one again at the time of the next data writing." | RAN + docs |
| B4 | The docs' list of MergeTree log tables is shorter than what a 26.8 server really writes (docs name 8; the stock 26.8 config has 23 log sections) | overview page vs `programs/server/config.xml` at v26.8.54.12 and RAN (05_log_tables_present.sql) | docs vs code disagree. Shown in README. |
| B5 | text_log is enabled by default since 24.8 (PR "Enable text_log by default", merged 2024-08-03) | https://github.com/ClickHouse/ClickHouse/pull/67428 ; RAN: stock 24.3.18.7 has no text_log, 24.8.14.39 has it (version-matrix.txt) | PR + RAN on two versions |
| B6 | Stock text_log level is `trace` | stock config.xml (`<text_log><level>trace</level>`) ; RAN: 19,992 of 20,108 text_log rows were Trace or Debug (text-log-level-26.8.txt) | code + RAN |
| B7 | The global profiler (samples all server threads every 10 s of real time and CPU time) is on by default since 25.10 | PR https://github.com/ClickHouse/ClickHouse/pull/88209 "Enable global profiler by default" (merged 2025-10-13); RAN: `global_profiler_real_time_period_ns` is absent in 24.3, 0 in 24.8/25.8/25.9, 10000000000 in 25.10.1.3832/26.8/26.11 (defaults-by-version.txt) | PR + RAN on 6 versions |
| B8 | Query profiler default: one sample per second, real and CPU timers both on | https://clickhouse.com/docs/concepts/features/performance/troubleshoot/sampling-query-profiler ; RAN: `query_profiler_real_time_period_ns` = `query_profiler_cpu_time_period_ns` = 1000000000 (26.8) | docs + RAN |
| B9 | An idle server still writes logs. In 120 idle seconds on 26.8 it added tens of thousands of rows (asynchronous_metric_log, trace_log, text_log, ...) | RAN: run-26.8.txt step 3 | RAN (one run, one machine, one version) |

## C. Retention and TTL
| # | Claim | Sources | Status |
|---|---|---|---|
| C1 | By default, system log table growth is unlimited | https://clickhouse.com/docs/operations/system-tables/overview ("By default, table growth is unlimited"); https://clickhouse.com/docs/reference/system-tables/query_log ("ClickHouse does not delete data from the table automatically") | docs |
| C2 | Code disagrees a little: a few small logs ship a default TTL in recent versions: processors_profile_log 30 days (DELETE), asynchronous_insert_log 3 days, blob_storage_log 30 days, aggregated_zookeeper_log 30 days, zookeeper_connection_log 30 days | `getDefaultTTL()` in src/Interpreters/{ProcessorsProfileLog,AsynchronousInsertLog,BlobStorageLog,AggregatedZooKeeperLog,ZooKeeperConnectionLog}.h (master); RAN on 26.8: 04_ttl_status.sql shows exactly these five with a TTL | code + RAN. The big ones (query_log, text_log, trace_log, metric_log, asynchronous_metric_log, part_log) have none. |
| C3 | Which of those defaults exist per version | Only 26.8 was audited with 04_ttl_status.sql. Older stock config.xml files carry TTLs for asynchronous_insert_log and blob_storage_log (24.3 onward) and processors_profile_log (25.8 onward) - read from the config files, not run | partly RAN |
| C4 | TTL is set per log with `<ttl>` inside the log's section, e.g. `event_date + INTERVAL 7 DAY DELETE` | overview page example; stock config.xml comments ("event_date + INTERVAL 7 DAY DELETE"); RAN: config.d/10-ttl-system-logs.xml on 24.3/24.8/25.8/26.8/26.11 | docs + code + RAN |
| C5 | `<engine>` together with `<ttl>` or `<partition_by>` makes the server exit | overview page; SystemLog.cpp ("If 'engine' is specified for system table, TTL parameters should be specified directly inside 'engine'") | docs + code. NOT run. |
| C6 | TTL deletes rows during background merges, not instantly. `merge_with_ttl_timeout` is the minimum gap between delete-TTL merges, default 14400 s | https://clickhouse.com/docs/resources/support-center/knowledge-base/data-management/when-is-ttl-applied ; RAN: system.merge_tree_settings shows 14400; demo step 4: expired rows were still there 25 s later and gone after `OPTIMIZE ... FINAL` | docs + RAN |
| C7 | A demo-only 20-second TTL shows deletion in under a minute | RAN: demo/local.d/ttl-20-seconds.xml, run-26.8.txt step 4 | RAN |
| C8 | ClickHouse Cloud: persisted log tables keep their data in object storage and are per-node; use clusterAllReplicas + merge() to see all | https://clickhouse.com/docs/operations/system-tables/overview (section "System tables in ClickHouse Cloud") | docs |
| C9 | ClickHouse Cloud security audit information in system tables "is retained for up to 30 days by default" and depends on merge frequency | https://clickhouse.com/docs/products/cloud/guides/security/audit-logging/database-audit-log | docs. Says nothing about how to change it for all logs; not repeated as a general rule. |

## D. Rotation: the `_0`, `_1` copies
| # | Claim | Sources | Status |
|---|---|---|---|
| D1 | If a log's table definition changes (new release, or different TTL/partition/engine in config), ClickHouse renames the old table to `<name>_N` and creates a new one | overview page ("If system table schema changed in a new release, then ClickHouse renames the current table and creates a new one"); stock config.xml comment ("old table will be renamed and new table will be created automatically"); src/Interpreters/SystemLog.cpp `prepareTable()` (rename to `_<suffix>`, first free number from 0); RAN on 24.3, 24.8, 25.8, 26.8, 26.11: adding the TTL file left `text_log_0` etc. with all old rows | docs + code + RAN |
| D2 | The old copy keeps its rows and has no TTL | RAN (03_rotated_copies.sql, 04_ttl_status.sql) | RAN |
| D3 | Since 26.7, rotated non-replicated copies without a TTL are marked `table_readonly`; TRUNCATE on them fails with Code 774 TABLE_IS_PERMANENTLY_READ_ONLY; DROP TABLE works | CHANGELOG.md, release 26.7: "Mark rotated non-replicated MergeTree system log tables without TTL as table_readonly ..."; SystemLog.cpp comments; RAN: 24.3, 24.8, 25.8 old copies not read-only and TRUNCATE works; 26.8 and 26.11 old copies read-only and TRUNCATE fails (version-matrix.txt, run-26.8.txt step 6) | changelog + code + RAN |
| D4 | `ALTER TABLE system.x MODIFY TTL` is not a durable way to set a TTL; the server compares the live definition with the one it builds from config and rotates on a difference | SystemLog.cpp `prepareTable()`; RAN on 25.8 and 26.8: the ALTER shows up at once and survives several flushes in the same process; after a restart the live `text_log` has NO TTL again and the ALTERed table is now `text_log_0` (22,755 rows on 26.8). | code + RAN |
| D5 | `merge('system', '^query_log')` reads the live table AND its `_N` copies | overview page ("Querying multiple versions") | docs. So dropping `_N` copies also drops that history from queries like this one and from the built-in dashboard's `merge('system','^metric_log')`. |
| D6 | max_table_size_to_drop: default 50 GB, applies to DROP TABLE and TRUNCATE of a MergeTree table; `SETTINGS max_table_size_to_drop = 0` lifts it for one statement (query-level since 23.12) | https://clickhouse.com/docs/reference/settings/server-settings/settings/max-table ; https://clickhouse.com/docs/resources/support-center/knowledge-base/troubleshooting/cannot-drop-table-or-partition-max-size-to-drop ; RAN: system.server_settings shows 50000000000 on 26.8 | docs + RAN (the limit itself was not triggered; no table here is that big) |
| D7 | Config fragments in config.d are merged in lexicographic order; `remove="remove"` deletes a node from the merged config | https://clickhouse.com/docs/concepts/features/configuration/server-config/configuration-files ; RAN: my first try had `disable-noisy-logs.xml` sort BEFORE `ttl-system-logs.xml`, so the later file put the sections back and nothing was disabled. The repo files are numbered 10- and 90- for that reason | docs + RAN (a real mistake I made) |
| D8 | Global `<system_tables><ttl>` section exists from 26.10; older servers ignore it or (26.8) refuse to start | CHANGELOG.md release 26.10 ("`system.*_log` tables can now be configured uniformly via `system_tables.*`"); PR https://github.com/ClickHouse/ClickHouse/pull/121563 ; RAN: version-matrix.txt: 24.3, 24.8, 25.8 start but ignore it (query_log gets no TTL); 26.8 refuses to start with `Unknown element 'system_tables'`; 26.11.9.22 starts and applies the TTL | changelog + PR + RAN |
| D9 | In the same release, `opentelemetry_span_log.finish_date` was renamed to `event_date` (kept as alias). Before that, an `event_date` TTL does not fit that table | CHANGELOG.md 26.10; RAN: 26.8 column is `finish_date` | changelog + RAN |

## E. Why the logs exist, and what happens if you delete them
| # | Claim | Sources | Status |
|---|---|---|---|
| E1 | query_log stores start time, duration, error messages, resource usage; not results | https://clickhouse.com/docs/reference/system-tables/query_log | docs |
| E2 | Docs advise against `log_queries = 0`: "information in this table is important for solving issues" | same page | docs |
| E3 | `log_queries = 0` (SET, or client flag) keeps a query out of query_log | https://clickhouse.com/docs/reference/system-tables/query_log ; RAN: run-26.8.txt step 9 (query run with SET/flag not found) | docs + RAN |
| E4 | text_log: server log messages; level capped by `text_log.level` | https://clickhouse.com/docs/reference/system-tables/text_log | docs |
| E5 | trace_log: stack traces from the sampling query profiler (and other trace types) | https://clickhouse.com/docs/reference/system-tables/trace_log ; sampling profiler page | docs |
| E6 | metric_log: history of system.metrics and system.events; asynchronous_metric_log: history of asynchronous metrics (hardware resource use such as CPU, memory, disk) | https://clickhouse.com/docs/reference/system-tables/metric_log ; .../asynchronous_metric_log ; https://clickhouse.com/docs/operations/monitoring | docs |
| E7 | part_log: events of data parts in MergeTree tables (new part, merge, mutation, download, remove, move) | https://clickhouse.com/docs/reference/system-tables/part_log | docs |
| E8 | Docs say "It is safe to truncate or drop this table at any time" on the pages for text_log, trace_log, part_log, query_log, metric_log, asynchronous_metric_log, processors_profile_log, query_thread_log, query_views_log, session_log, crash_log, error_log, backup_log, blob_storage_log, asynchronous_insert_log, opentelemetry_span_log, zookeeper_log | the pages above (grep of the 17 pages, saved while researching) | docs |
| E9 | ClickHouse runs without any log table. RAN on 26.8: all 23 log sections removed, restart, INSERT 100,000 rows, SELECT, OPTIMIZE FINAL, ALTER UPDATE with mutations_sync = 2, SYSTEM FLUSH LOGS: all succeeded; 0 "Failed to flush system log" lines | RAN: run-26.8.txt step 8 | RAN, one version, one single-node server. Replicated / cluster setups NOT tested. |
| E10 | Removing a section does not drop the table; the old table stays attached and frozen | RAN: step 8 (newest query_log row stayed old) | RAN |
| E11 | The built-in `/dashboard` charts read `merge('system','^metric_log')` and `asynchronous_metric_log` | RAN: demo/dashboard-queries.sh counts `system.dashboards` on 26.8: the Overview dashboard has 19 charts, 14 read `merge('system','^metric_log')` and 5 read asynchronous_metric_log (output/dashboard-queries-26.8.txt); docs: https://clickhouse.com/docs/operations/monitoring (dashboard; resource utilization collected in asynchronous_metric_log) | RAN + docs |
| E12 | With metric_log gone, that dashboard query fails | RAN: step 8 -> Code 636 CANNOT_EXTRACT_TABLE_STRUCTURE "There are no tables satisfied provided regexp" | RAN. I ran the SQL, not the web page. |
| E13 | ClickHouse Cloud's Query insights page is built on system.query_log | https://clickhouse.com/docs/products/cloud/features/sql-console-features/query-insights ; https://clickhouse.com/docs/products/cloud/features/monitoring/cloud-console | docs. Not tested (no Cloud account used). |
| E14 | Background merge/mutation failures are not in query_log; look in part_log, text_log, mutations | https://clickhouse.com/docs/resources/support-center/knowledge-base/troubleshooting/find-failed-merges-and-mutations | docs |
| E15 | query_log answers "which queries failed" and "which cost the most" | RAN: sql/07_what_i_would_lose.sql before and after TRUNCATE | RAN |
| E16 | Keeping text_log at `information` instead of `trace`: 20,108 rows / 384.91 KiB compressed -> 116 rows / 16.58 KiB for the same workload | RAN: demo/text-log-level.sh, text-log-level-26.8.txt | RAN (26.8, ~30 s workload) |

| E17 | crash_log: docs say it is created only on a fatal error; on 26.8 an empty crash_log table existed | https://clickhouse.com/docs/reference/system-tables/crash_log ; RAN: run-26.8.txt step 5 lists `crash_log (none)` | docs vs run disagree; shown in README |

## F. Recommendation (judgment, not documentation)
Issue #14 v2 no longer gives one rule: the README decision guide (who reads the logs -> short TTL / keep + TTL / archive first / switch off) is my judgment, built on sections H-K. The per-table table in README.md is also judgment. The retention numbers (query_log 30 d, error_log 30 d, part_log 14 d, metric_log 14 d, asynchronous_metric_log 14 d, text_log 7 d, trace_log 7 d) are starting points. The only number that comes from ClickHouse is the 30-day example in the docs.

## G. Claims dropped because I could not verify them
- "ClickHouse Cloud keeps system logs for 30 days by default" as a blanket claim: the only official statement is about audit information (C9).
- "Cloud lets you set per-table system log TTL in config.d": not found in the docs; not claimed.
- That the author's 50.7 GB contains `_N` rotated copies: unknown. The audit query is how to find out.
- Any per-table breakdown of the author's 50.7 GB beyond text_log = 4.1 GB.
- Which version the author runs: unknown; the article gives version notes instead.
- Third-party posts (diskvet.dev, clickhouse.guru, IBM Instana docs) were used only as leads. Nothing is cited from them; each point they made was re-checked against docs, source or a run.

## H. Compliance (checked from primary sources where I could; none of this is legal advice)
| # | Claim | Source | Status |
|---|---|---|---|
| H1 | SOC 2 criteria set no fixed retention period for logs. I searched the full 2017 TSC PDF text for "retention/retain": it appears only in confidentiality (C1.1: "determine the period over which the confidential information is to be retained") and privacy (P4.2: personal information "retained for no longer than necessary to fulfill the stated purposes, unless a law or regulation specifically requires otherwise"), plus unrelated HR wording | AICPA 2017 Trust Services Criteria (rev. March 2020) PDF: https://assets.ctfassets.net/rb9cdnjh59cm/72xv4p67HVXKp6CjWmjkPk/1cdbfa19f6307e2720396b66a6194dc9/trust-services-criteria-updated-copyright.pdf | primary (AICPA-hosted PDF), grep'd by me |
| H2 | CC7.2: "The entity monitors system components and the operation of those components for anomalies that are indicative of malicious acts, natural disasters, and errors ...; anomalies are analyzed to determine whether they represent security events." Point of focus includes "logging of unusual system activities". CC7.3: "evaluates security events to determine whether they could or have resulted in a failure ... (security incidents) and, if so, takes actions to prevent or address such failures." | same PDF | primary |
| H3 | SOC 2 Type 2 = controls tested for operating effectiveness throughout a period; Type 1 = point in time | AICPA SOC 2 Guide AAG-SOP 1.05: https://assets.ctfassets.net/rb9cdnjh59cm/2paxzm46AxmwDDSZGkdtFS/c01813c67d26de154898653c121a92ea/AAGSOP22E.pdf ; PwC Viewpoint copy: https://viewpoint.pwc.com/dt/us/en/aicpav2/aag-sop/aag-sop/aag-sop1/aag-sop1_contents_of_the_soc_2.html | primary (read via search excerpt, not whole guide) |
| H4 | Implication "keep logs covering the audit period" is MY inference from H3, not text in the criteria. The article words it as "controls worked across the whole audit period" | inference | labelled judgment |
| H5 | PCI DSS v4.0.1 req. 10.5.1: "Retain audit log history for at least 12 months, with at least the most recent three months immediately available for analysis." Guidance: immediately available can mean online, archived, or restored quickly from backup | PCI DSS v4.0.1 June 2024 PDF (a copy hosted at https://www.middlebury.edu/sites/default/files/2025-01/PCI-DSS-v4%5F0%5F1.pdf; the official PCI SSC document library needs a form) ; cross-check https://learn.microsoft.com/en-us/entra/standards/pci-requirement-10 | primary text via a copy; two sources agree |
| H6 | In PCI DSS v3.2.1 the same rule was 10.7: "Retain audit trail history for at least one year, with a minimum of three months immediately available for analysis" | https://forum.pcinetwork.org/t/10-7-retain-audit-trail-history-for-at-least-one-year-with-a-minimum-of-three-months-immediately-available-for-analysis/1502 ; https://ce.prod.cloudaware.com/frameworks/pci-dss-v3.2.1/10/07/ | secondary only; article cites 10.5.1 only |
| H7 | HIPAA 45 CFR 164.312(b) Audit controls: "Implement hardware, software, and/or procedural mechanisms that record and examine activity in information systems that contain or use electronic protected health information." No retention period in it | eCFR https://www.ecfr.gov/current/title-45/subtitle-A/subchapter-C/part-164/subpart-C/section-164.312 (fetched via the eCFR renderer API) | primary |
| H8 | 164.316(b)(2)(i) Time limit (Required): "Retain the documentation required by paragraph (b)(1) of this section for 6 years from the date of its creation or the date when it last was in effect, whichever is later." (b)(1) covers policies and procedures and a record of actions, activities or assessments. The text does not say raw audit logs are that documentation | eCFR section 164.316 | primary. "Raw logs count or not" is UNRESOLVED; the article says the text does not say |
| H9 | ISO/IEC 27001:2022 A.8.15: "Logs that record activities, exceptions, faults and other relevant events shall be produced, stored, protected and analysed." The control sets no retention period | secondary quotes only (standard is paywalled): https://controlstack.au/controls/iso27001-annex-a-8-15-logging-of-activities-and-events/ ; https://consultantslikeus.co.uk/post/iso27001-2022-a8-15-logging/ | secondary; article says "no period in the control wording" |
| H10 | GDPR Art. 5(1)(c) data minimisation ("adequate, relevant and limited to what is necessary") and 5(1)(e) storage limitation | EUR-Lex https://eur-lex.europa.eu/legal-content/EN/TXT/HTML/?uri=CELEX:32016R0679 ; text checked on https://gdpr-info.eu/art-5-gdpr/ | primary |
| H11 | SOX: no rule found that sets retention for database system logs. 17 CFR 210.2-06 gives seven years for the accountant's audit and review records (workpapers etc.), i.e. an auditor obligation | eCFR https://www.ecfr.gov/current/title-17/chapter-II/part-210/subpart-A/section-210.2-06 | primary for 210.2-06; the "no rule for system logs" part is absence of evidence, not stated in the article |
| H12 | ClickHouse Cloud calls session_log and query_log its "security relevant" audit logs, retained "up to 30 days by default", and suggests materialized views or export to S3/GCS/Azure/SIEM for longer | https://clickhouse.com/docs/products/cloud/guides/security/audit-logging/database-audit-log | docs |
| H13 | session_log is created only when the config has a `session_log` section; the section is commented out in the default config | https://clickhouse.com/docs/operations/system-tables/session_log | docs |
| H14 | System logs are mutable: default user TRUNCATEd query_log; a user with only SELECT got ACCESS_DENIED (Code 497) | RAN: demo/who-can-delete.sh -> output/who-can-delete-26.8.txt | RAN (26.8). Not tested: whether ClickHouse offers any immutability feature |

## I. Grafana and Prometheus
| # | Claim | Source | Status |
|---|---|---|---|
| I1 | The plugin ships Query Analysis, Data Analysis, Cluster Analysis (plus OTel and "ClickHouse System Dashboards") | https://grafana.com/docs/plugins/grafana-clickhouse-datasource/latest/ ; https://github.com/grafana/clickhouse-datasource | docs |
| I2 | Query Analysis: 11 of 11 panel queries read `${query_log}`, a dashboard variable whose default is `system.query_log` | RAN: demo/grafana-dashboard-tables.sh on src/dashboards/query-analysis.json at tag v4.25.0 (latest release when checked, 2026-12-02) | RAN on the real JSON, not on a live Grafana |
| I3 | Data Analysis reads tables, columns, disks, parts, databases, dictionaries, detached_parts; Cluster Analysis reads clusters, databases, tables, columns, merges, mutations, replicas. Neither reads a `*_log` table | same script; ClickHouse KB grant list https://clickhouse.com/docs/resources/support-center/knowledge-base/security/grafana-dashboard-grants lists the same tables plus query_log | RAN + docs agree |
| I4 | The plugin's "Advanced ClickHouse Monitoring Dashboard" reads metric_log (34 queries) and asynchronous_metric_log (12) via `merge('system', ...)` | same script; the KB page above says its panels read the metric log tables through `merge` | RAN + docs |
| I5 | Prometheus endpoint exposes system.metrics, system.events, system.asynchronous_metrics (also errors, histograms, dimensional metrics); no log table is listed | https://clickhouse.com/docs/concepts/features/connect-to-clickhouse/prometheus/metrics ; RAN: demo/monitoring-without-logs.sh (every log off, endpoint still served 9,375 lines) | docs + RAN |
| I6 | With all logs off: Grafana-style query on system.query_log fails Code 60; `merge('system','^metric_log')` fails Code 636; system.parts query works | RAN: output/monitoring-without-logs-26.8.txt. I ran the SQL, not a Grafana instance | RAN. One log-like view, `user_query_log`, still existed; I did not investigate it |
| I7 | `system.query_log` holds query text of all users, so the KB says leave it out of the Grafana role if dashboard users must not see queries | KB page above | docs |
| I8 | NOT checked: other monitoring tools (Datadog, Percona, operators). Not claimed anywhere | | dropped |

## J. Archiving
| # | Claim | Source | Status |
|---|---|---|---|
| J1 | `INSERT INTO FUNCTION s3(...) SELECT ... FROM system.query_log` writes a Parquet object that `s3()` reads back (21 rows, 20 tagged). Tested against a local S3-compatible mock (moto_server), dummy credentials, NOT real AWS S3. `SELECT *` also worked on 26.8, but system log schemas change between releases | RAN: demo/archive-s3.sh -> output/archive-s3-26.8.txt A1-A3. Table function docs: https://clickhouse.com/docs/sql-reference/table-functions/s3 | RAN on a mock |
| J2 | `<ttl>... TO VOLUME 'cold', ... DELETE</ttl>` plus `<storage_policy>logs_tiered</storage_policy>` inside `<query_log>` is accepted on 26.8.54.12; parts moved to an S3 disk (mock) after the demo TTL (20 s); 30 of 30 test queries still readable; 28 objects in the bucket | RAN: demo/archive-tier.sh -> output/archive-tier-26.8.txt. Source: SystemLog.cpp reads `storage_policy` (and refuses it when `engine` is set) | RAN on a mock, one version. A real S3 disk has costs (requests, egress) I did not measure |
| J3 | Materialized view on `system.query_log` fires on log flushes (20 of 20), archive survives TRUNCATE of the log | RAN: demo/archive-mv.sh -> output/archive-mv-*.txt | RAN on 24.3, 24.8, 25.8, 26.8, 26.11 |
| J4 | After rotation by config change: on 26.8.54.12 the view stays on `query_log_0` and the archive stops (0 of 20); on 24.3.18.7, 24.8.14.39, 25.8.33.6 and 26.11.9.22 the view is on the new table (20 of 20) | RAN: output/archive-mv-*.txt | RAN. Trigger was a TTL config change. Altinity's KB reports the stop on 24.10 to 26.7 after upgrades (which rotate the same way) and I could NOT reproduce it on 24.3, 24.8, 25.8 with a config-change rotation, so the article says only what I saw |
| J5 | A materialized view into an S3 table on a dead endpoint: `SYSTEM FLUSH LOGS` timed out at 180 s and 0 of 20 test queries appeared in query_log on 26.8; healthy target 20 of 20 | RAN: output/archive-s3-26.8.txt B1-B2. Matches the warning in https://kb.altinity.com/altinity-kb-setup-and-maintenance/altinity-kb-export-system-logs/ | RAN once, one version |
| J6 | The Altinity page says `SystemLogErrorOnFlush` counts failed flushes. In my run `system.events` returned no such row after the failure | output/archive-s3-26.8.txt B3 (empty) | NOT claimed in the article; unclear (maybe the event is only created when it fires and the flush had not yet failed, or it differs by version) |
| J7 | Not tested: archiving to real AWS S3/GCS/Azure, the `url`/`file` targets, replicated clusters, Cloud, named collections, Altinity's claim that two servers writing one S3 key lose rows | | dropped |

## K. Personal data in logs
| # | Claim | Source | Status |
|---|---|---|---|
| K1 | A literal in a query (an email) is stored in query_log (2 rows) and text_log (1 row). With `query_masking_rules` it was stored masked in both (0 raw, 2 and 1 masked) | RAN: demo/personal-data-in-logs.sh. Stock config.xml comment: query masking rules apply to "both text logs and system.query_log" | RAN (26.8) |
| K2 | This is a GDPR-relevant example only: whether any particular query text counts as personal data in your case is a legal judgment | | judgment |

## L. Uncertain or contradicting items to know about
- PCI "10.7": correct for v3.2.1, but v4.x numbers it 10.5.1. The article uses 10.5.1.
- HIPAA 6 years applies to required documentation, and I could not confirm from the text that raw logs count.
- ISO 27001 wording is from secondary sources because the standard is paywalled.
- The PCI v4.0.1 text came from a copy of the official PDF; I could not fetch the PCI SSC original.
- The S3 tests used a mock server; the S3-disk TTL move was seen on one version.
