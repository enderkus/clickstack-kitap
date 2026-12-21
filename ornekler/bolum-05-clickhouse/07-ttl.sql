-- kitap_deneme tablosuna "7 günden eski satırları sil" kuralı ekleyelim.
-- Tablodaki kayıtlar 1 ve 2 Aralık 2026 tarihli; bu kural onları hemen eskimiş sayar.
SELECT count() AS once FROM kitap_deneme;

ALTER TABLE kitap_deneme MODIFY TTL zaman + INTERVAL 7 DAY;

-- MODIFY TTL varsayılan olarak mevcut parçalara da uygulanır (materialize_ttl_after_modify = 1)
SELECT count() AS sonra FROM kitap_deneme;

DROP TABLE kitap_deneme;
