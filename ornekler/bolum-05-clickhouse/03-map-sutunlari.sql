-- Map sütunundan değer okumak: hangi sürüm ne kadar yavaş?
SELECT
    ResourceAttributes['service.version']        AS surum,
    count()                                      AS istek,
    countIf(StatusCode = 'Error')                AS hata,
    round(quantile(0.95)(Duration) / 1e6)        AS p95_ms
FROM otel_traces
WHERE ServiceName = 'odeme-api' AND SpanKind = 'Server'
GROUP BY surum
ORDER BY surum;

-- Map değerleri metindir: sayı gibi kullanmak için dönüştürün
SELECT
    SpanAttributes['odeme.yontemi']                          AS yontem,
    count()                                                  AS odeme,
    round(sum(toFloat64OrZero(SpanAttributes['odeme.tutar']))) AS toplam_tl
FROM otel_traces
WHERE ServiceName = 'odeme-api' AND SpanKind = 'Server' AND StatusCode != 'Error'
GROUP BY yontem
ORDER BY toplam_tl DESC;
