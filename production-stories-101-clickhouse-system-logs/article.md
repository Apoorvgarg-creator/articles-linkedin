# 50.7 GB on disk. Only 0.14 GB was my data.

*Production Stories, Issue #14*

I went looking for what filled a ClickHouse database. The total was 50.7 GB compressed. My real data was 0.14 GB. Nearly all the rest was the database's own diary: its system logs. The diary was about 360 times bigger than my data.

I expected a one-line fix: "add a TTL" (a rule that deletes old rows). I found six surprises instead. And a question I could not answer for you: should you delete the diary at all?

![50.7 GB in total. The red line is my data, drawn to scale.](diagrams/diary-vs-data.png)

## The diary

ClickHouse writes notes about itself: every query, every message, every merge of data pieces. Each kind of note goes into its own table in the `system` database. Think of each table as a drawer.

![Six drawers and the question each one answers.](diagrams/drawers.png)

## What surprised me

1. **Unlimited by default.** The docs say it plainly: "By default, table growth is unlimited." And `text_log` ships at level `trace`. In my test, 19,992 of 20,108 rows were Trace or Debug.
2. **It grows while nobody uses it.** A quiet test server added 38,607 rows in 120 seconds. `asynchronous_metric_log` saves health numbers every second.
3. **The fix leaves a copy behind.** Add a TTL in config and ClickHouse renames the old table to `text_log_0` and starts a fresh one. The old copy keeps its rows and has no TTL. Upgrades can do this too.

![A new cover leaves the old volume on the shelf.](diagrams/old-volume-stays.png)

4. **`ALTER TABLE ... MODIFY TTL` does not last.** It works until the next restart. Then ClickHouse sees a table that does not match the config, renames it, and builds a new one without the TTL.
5. **Old copies become read-only (26.7+).** `TRUNCATE` fails with `TABLE_IS_PERMANENTLY_READ_ONLY`. `DROP TABLE` works.
6. **Deleting is safe for the database, not for what reads it.** I removed every log section: inserts, merges and updates all worked. Then I checked who reads the diary.

## Who reads the diary?

- **Grafana.** The plugin's Query Analysis dashboard reads `query_log` in all 11 of its panel queries. Data Analysis and Cluster Analysis read live tables only. The plugin's Advanced Monitoring dashboard reads `metric_log` and `asynchronous_metric_log`. With `query_log` gone, my test of the Query Analysis count query failed with "Unknown table".
- **Prometheus.** Its endpoint reads live metrics. I turned every log off and it still served about 9,400 lines.
- **ClickHouse Cloud.** Query insights is built on `query_log` (docs, not tested).
- **Auditors.** This is where I was careful. SOC 2 sets no retention number. CC7.2 and CC7.3 ask you to monitor and respond to security events. Your own policy sets the period, and a Type II audit tests that your controls worked across the whole audit period. PCI DSS 4.0.1 (10.5.1) does set one: 12 months, with 3 months immediately available. HIPAA 164.312(b) requires audit controls but gives no period for the logs. 164.316 requires 6 years for required documentation; the text does not say whether raw logs count. ISO 27001 A.8.15 says logs must be stored and protected, with no period.
- **Privacy law.** GDPR Article 5 asks for data minimisation and storage limits. A query with an email in it put that email in `query_log` and `text_log`, until I added `query_masking_rules`.

One more surprise: the diary is not tamper-proof. In my demo the default user could TRUNCATE `query_log`. A SELECT-only user could not. `session_log` (logins) is off by default.

## Choose by reader

![Who reads the diary, and what to do about it.](diagrams/who-reads-the-diary.png)

- **Only me:** a short TTL.
- **A dashboard:** keep what the charts read, with a TTL as long as they look back.
- **An auditor or policy:** archive first, then a TTL on the local copy.
- **Nobody:** switch it off.

## Archiving, tested

I tested three ways, against a local S3-compatible server (not real AWS):

- **Copy out.** `INSERT INTO FUNCTION s3(...) SELECT ... FROM system.query_log` wrote a Parquet object and I read it back.
- **Cold disk.** `TTL ... TO VOLUME 'cold'` in the config is accepted. Parts moved to the S3 disk and stayed queryable.
- **Materialized view.** A view copied every row into my own table, and it survived `TRUNCATE`.

Two more surprises. On 26.8, after a config change, the view stayed attached to the renamed `query_log_0`, so the archive silently stopped filling. 24.3, 24.8, 25.8 and 26.11 kept filling it. And a view pointing at a dead S3 endpoint stopped the local log too: on 26.8, 0 of my 20 test queries landed.

## Check yours

```sql
SELECT name, dependencies_table FROM system.tables
WHERE database = 'system' AND name LIKE 'query_log%';
```

If the view hangs on `query_log_0`, rebuild it. `sql/01_size_audit.sql` shows sizes. `sql/03_rotated_copies.sql` lists old copies.

Which table is the biggest one in your `system` database, and who reads it?
