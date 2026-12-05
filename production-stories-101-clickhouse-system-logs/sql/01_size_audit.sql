-- 01_size_audit.sql
-- Where do the bytes live? One row per table, biggest first.
-- Only active parts count (parts that a merge replaced are waiting to be deleted).
SELECT
    database,
    `table`,
    formatReadableSize(sum(data_compressed_bytes))   AS compressed,
    formatReadableSize(sum(data_uncompressed_bytes)) AS uncompressed,
    sum(rows)                                        AS total_rows,
    sum(data_compressed_bytes)                       AS compressed_bytes
FROM system.parts
WHERE active
GROUP BY database, `table`
ORDER BY compressed_bytes DESC
LIMIT 20;
