-- 06_cleanup_rotated.sql
-- STEP 1: print the DROP statements and read them. Run nothing you have not read.
SELECT concat('DROP TABLE system.`', name, '` SYNC;') AS statement
FROM system.tables
WHERE database = 'system' AND match(name, '_log_[0-9]+$')
ORDER BY name;
-- STEP 2: run the printed statements yourself.
-- TRUNCATE does not work on these old copies in 26.8 (see demo/output/05-cleanup.txt); DROP does.
-- Tables over max_table_size_to_drop (default 50 GB) need: DROP TABLE ... SYNC SETTINGS max_table_size_to_drop = 0;
