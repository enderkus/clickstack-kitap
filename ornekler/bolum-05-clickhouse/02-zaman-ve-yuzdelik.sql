-- odeme-api'nin beş dakikalık dilimlerde istek sayısı, hata sayısı ve yavaşlık ölçüleri
SELECT
    toStartOfFiveMinutes(Timestamp)              AS zaman,
    count()                                      AS istek,
    countIf(StatusCode = 'Error')                AS hata,
    round(avg(Duration) / 1e6)                   AS ort_ms,
    round(quantile(0.95)(Duration) / 1e6)        AS p95_ms
FROM otel_traces
WHERE ServiceName = 'odeme-api' AND SpanKind = 'Server'
GROUP BY zaman
ORDER BY zaman;
