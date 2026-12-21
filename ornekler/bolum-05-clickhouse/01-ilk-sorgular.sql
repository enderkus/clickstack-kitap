-- Son 5 log kaydı
SELECT Timestamp, ServiceName, SeverityText, Body
FROM otel_logs
WHERE ServiceName = 'magaza-web'
ORDER BY Timestamp DESC
LIMIT 5;

-- Servis ve seviyeye göre log sayıları
SELECT ServiceName, SeverityText, count() AS adet
FROM otel_logs
WHERE ResourceAttributes['deployment.environment.name'] = 'uretim'
GROUP BY ServiceName, SeverityText
ORDER BY ServiceName, SeverityText;
