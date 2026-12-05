-- 02_system_vs_app.sql
-- The diary vs the data: system.* tables against everything else, one row each.
-- Replace nothing: it works on any server.
SELECT
    if(database = 'system', 'system logs (the diary)', 'your data') AS what,
    formatReadableSize(sum(data_compressed_bytes))   AS compressed,
    formatReadableSize(sum(data_uncompressed_bytes)) AS uncompressed,
    sum(data_compressed_bytes)                       AS compressed_bytes
FROM system.parts
WHERE active AND database NOT IN ('INFORMATION_SCHEMA', 'information_schema')
GROUP BY what
ORDER BY compressed_bytes DESC;
