-- Bölüm 16: Sık gruplanan bir attribute'u kendi sütununa çıkarmak.
-- Önce deneme tablosunda (kitap_deneme.loglar) ölçün, sonra gerçek tabloya uygulayın.

-- 1) Sütunu ekle: bundan sonra yazılan her satırda değer, yazılırken hesaplanır
ALTER TABLE default.otel_logs
    ADD COLUMN IF NOT EXISTS OdemeYontemi LowCardinality(String)
    MATERIALIZED LogAttributes['odeme.yontemi'] CODEC(ZSTD(3));

-- 2) Eski satırları da doldur (bir mutation; büyük tablolarda zaman alır)
ALTER TABLE default.otel_logs MATERIALIZE COLUMN OdemeYontemi SETTINGS mutations_sync = 1;

-- 3) Kontrol
SELECT OdemeYontemi, count() FROM default.otel_logs WHERE OdemeYontemi != '' GROUP BY OdemeYontemi;
