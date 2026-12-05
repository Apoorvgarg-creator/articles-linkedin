-- 03_rotated_copies.sql
-- Old renamed log tables look like text_log_0, query_log_1, ...
-- The server stops writing to them. Nothing deletes their rows for you.
SELECT
    `table`,
    formatReadableSize(sum(data_compressed_bytes)) AS compressed,
    sum(rows)                                      AS total_rows,
    min(modification_time)                         AS oldest_part_written,
    max(modification_time)                         AS newest_part_written
FROM system.parts
WHERE active AND database = 'system' AND match(`table`, '_log_[0-9]+$')
GROUP BY `table`
ORDER BY sum(data_compressed_bytes) DESC;
