-- 05_log_tables_present.sql
-- Which system log tables does THIS server write? (a section in config = a table)
SELECT name, engine FROM system.tables
WHERE database = 'system' AND engine = 'MergeTree'
ORDER BY name;
