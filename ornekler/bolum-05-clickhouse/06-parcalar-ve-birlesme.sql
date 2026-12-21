-- Kendi küçük tablomuzu oluşturup parçaların (part) nasıl oluştuğunu ve birleştiğini izleyelim.
DROP TABLE IF EXISTS kitap_deneme;

CREATE TABLE kitap_deneme
(
    zaman  DateTime,
    servis LowCardinality(String),
    sure   UInt32
)
ENGINE = MergeTree
PARTITION BY toDate(zaman)
ORDER BY (servis, zaman);

-- Üç ayrı INSERT: her biri diskte ayrı bir parça oluşturur
INSERT INTO kitap_deneme VALUES ('2026-12-01 10:00:00', 'odeme', 120), ('2026-12-01 10:00:01', 'sepet', 8);
INSERT INTO kitap_deneme VALUES ('2026-12-01 10:00:02', 'odeme', 340);
INSERT INTO kitap_deneme VALUES ('2026-12-02 09:00:00', 'katalog', 15);

SELECT partition, name, rows FROM system.parts
WHERE table = 'kitap_deneme' AND active ORDER BY name;

-- Birleştirmeyi beklemek yerine elle tetikleyelim
OPTIMIZE TABLE kitap_deneme FINAL;

SELECT partition, name, rows FROM system.parts
WHERE table = 'kitap_deneme' AND active ORDER BY name;
