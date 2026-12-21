-- Bölüm 16: Sinyal başına saklama süresi.
-- ÖNCE YEDEK ALIN (01-yedek.sql). Süreyi kısaltmak, süresi dolan veriyi kalıcı olarak siler.
-- Her tablonun TTL ifadesi kendi zaman sütununu kullanır: SHOW CREATE TABLE ile kontrol edin.

-- Log'lar: 14 gün
ALTER TABLE default.otel_logs               MODIFY TTL toDateTime(Timestamp) + toIntervalDay(14);
ALTER TABLE default.otel_logs_kv_rollup_15m MODIFY TTL Timestamp + toIntervalDay(14);

-- Trace'ler ve oturum kayıtları: 7 gün
ALTER TABLE default.otel_traces               MODIFY TTL toDate(Timestamp) + toIntervalDay(7);
ALTER TABLE default.otel_traces_kv_rollup_15m MODIFY TTL Timestamp + toIntervalDay(7);
ALTER TABLE default.hyperdx_sessions          MODIFY TTL TimestampTime + toIntervalDay(7);

-- Metrikler: 90 gün (az yer kaplarlar, uzun dönem karşılaştırma için değerlidirler)
ALTER TABLE default.otel_metrics_gauge                 MODIFY TTL toDateTime(TimeUnix) + toIntervalDay(90);
ALTER TABLE default.otel_metrics_sum                   MODIFY TTL toDateTime(TimeUnix) + toIntervalDay(90);
ALTER TABLE default.otel_metrics_histogram             MODIFY TTL toDateTime(TimeUnix) + toIntervalDay(90);
ALTER TABLE default.otel_metrics_summary               MODIFY TTL toDateTime(TimeUnix) + toIntervalDay(90);
ALTER TABLE default.otel_metrics_exponential_histogram MODIFY TTL toDateTime(TimeUnix) + toIntervalDay(90);

-- Sonucu kontrol edin
SELECT table, extract(engine_full, 'TTL (.+?) SETTINGS') AS ttl
FROM system.tables
WHERE database = 'default' AND engine_full LIKE '%TTL%'
ORDER BY table;
