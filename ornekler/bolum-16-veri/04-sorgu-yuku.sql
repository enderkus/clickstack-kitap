-- Bölüm 16: ClickStack'in ClickHouse'a gönderdiği sorguların kaynağı.
-- Her sorgu, log_comment alanında hangi ekrandan geldiğini (surface) taşır.
SELECT
    JSONExtractString(log_comment, 'surface') AS ekran,
    count() AS sorgu,
    formatReadableSize(sum(read_bytes)) AS okunan,
    round(avg(query_duration_ms)) AS ort_ms,
    max(query_duration_ms) AS en_uzun_ms
FROM system.query_log
WHERE type = 'QueryFinish' AND startsWith(query_id, 'hdx-')
GROUP BY ekran
ORDER BY sum(read_bytes) DESC;
