-- 04_ttl_status.sql
-- Which system log tables have a TTL? "(none)" means the table grows until you delete rows yourself.
SELECT
    name AS `table`,
    if(position(engine_full, ' TTL ') > 0,
       extract(engine_full, ' TTL (.*?)(?: SETTINGS .*)?$'),
       '(none)') AS ttl
FROM system.tables
WHERE database = 'system' AND engine = 'MergeTree'
ORDER BY name;
