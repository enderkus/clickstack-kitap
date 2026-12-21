-- Bölüm 16: default veritabanının (bütün ClickStack tablolarının) yedeği.
-- Önce yedek.xml'i container'a kopyalayın (README'ye bakın).
BACKUP DATABASE default TO File('/var/lib/clickhouse/yedekler/default-2026-12-21.zip');

SELECT name, status, formatReadableSize(total_size) AS boyut, formatReadableSize(compressed_size) AS arsiv
FROM system.backups ORDER BY start_time DESC LIMIT 1;
