-- Bölüm 16: Performans denemeleri için 3 milyon satırlık sentetik bir log tablosu.
-- Tablo, ClickStack'in otel_logs tablosuyla birebir aynı yapıda (indeksler ve TTL dahil).
CREATE DATABASE IF NOT EXISTS kitap_deneme;
DROP TABLE IF EXISTS kitap_deneme.loglar;
CREATE TABLE kitap_deneme.loglar AS default.otel_logs;   -- sütunlar, indeksler, TTL: hepsi kopyalanır
-- 05-materyalize-sutun.sql daha önce çalıştırıldıysa, o sütun da kopyalanır. Deneme için onu çıkarıyoruz.
ALTER TABLE kitap_deneme.loglar DROP COLUMN IF EXISTS OdemeYontemi;

INSERT INTO kitap_deneme.loglar
    (Timestamp, ServiceName, SeverityText, SeverityNumber, Body, ResourceAttributes, LogAttributes)
SELECT
    now64(9) - toIntervalMillisecond(number * 201)                       AS Timestamp,   -- son ~7 gün
    ['web', 'katalog', 'odeme'][number % 3 + 1]                          AS ServiceName,
    if(durum >= 500, 'error', if(durum >= 400, 'warn', 'info'))          AS SeverityText,
    if(durum >= 500, 17, if(durum >= 400, 13, 9))                        AS SeverityNumber,
    concat(yol, ' ', toString(durum), ' ', toString(sure), 'ms')         AS Body,
    map('service.name', ServiceName,
        'service.version', ['1.8.1', '1.9.0'][number % 2 + 1],
        'deployment.environment.name', 'uretim',
        'host.name', concat('sunucu-', toString(number % 8)))            AS ResourceAttributes,
    map('http.route', yol,
        'http.response.status_code', toString(durum),
        'odeme.yontemi', multiIf(h % 100 < 70, 'kredi-karti', h % 100 < 85, 'havale', h % 100 < 95, 'cuzdan', 'kapida-odeme'),
        'musteri.id', concat('m-', toString(h % 200000)),
        'sepet.tutar', toString(cityHash64(number, 1) % 2000),
        'istek.id', hex(cityHash64(number, 2)),
        'kitap.id', toString(cityHash64(number, 3) % 5000),
        'bolge', ['istanbul', 'ankara', 'izmir', 'bursa', 'antalya'][h % 5 + 1],
        'cihaz', ['mobil', 'masaustu', 'tablet'][h % 3 + 1],
        'deneme.grubu', ['A', 'B'][h % 2 + 1],
        'user_agent.original', ['Mozilla/5.0 (Linux; Android 15) Mobile', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
                                'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_2)', 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_2)'][h % 4 + 1],
        'sure.ms', toString(sure))                                       AS LogAttributes
FROM
(
    SELECT number,
           cityHash64(number) AS h,
           ['/kitaplar', '/kitap/:id', '/sepet/:id', '/odeme', '/rapor'][number % 5 + 1] AS yol,
           [200, 200, 200, 201, 404, 409, 500][h % 7 + 1] AS durum,
           20 + h % 480 AS sure
    FROM numbers(3000000)
);

-- sikistirilmis: verinin diskteki boyutu, ham: sıkıştırılmamış hâli,
-- indeksler: metin indekslerinin boyutu, toplam_disk: hepsi birlikte
SELECT sum(rows) AS satir, count() AS parca,
       formatReadableSize(sum(data_compressed_bytes)) AS sikistirilmis,
       formatReadableSize(sum(data_uncompressed_bytes)) AS ham,
       formatReadableSize(sum(secondary_indices_compressed_bytes)) AS indeksler,
       formatReadableSize(sum(bytes_on_disk)) AS toplam_disk
FROM system.parts WHERE database = 'kitap_deneme' AND table = 'loglar' AND active;
