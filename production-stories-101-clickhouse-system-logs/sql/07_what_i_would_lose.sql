-- 07_what_i_would_lose.sql
-- The two questions query_log answers when something went wrong yesterday.
-- If query_log is empty or disabled, both come back empty.

-- 1) Which queries failed, and why?
SELECT event_time, exception_code, substring(exception, 1, 90) AS reason, substring(query, 1, 50) AS query
FROM system.query_log
WHERE type IN ('ExceptionBeforeStart', 'ExceptionWhileProcessing') AND event_date >= today() - 1
ORDER BY event_time DESC
LIMIT 5;

-- 2) Which query shapes cost the most time?
SELECT normalized_query_hash, count() AS runs, round(avg(query_duration_ms), 1) AS avg_ms,
       max(query_duration_ms) AS max_ms, any(substring(query, 1, 60)) AS example
FROM system.query_log
WHERE type = 'QueryFinish' AND is_initial_query AND event_date >= today() - 1
GROUP BY normalized_query_hash
ORDER BY sum(query_duration_ms) DESC
LIMIT 3;
