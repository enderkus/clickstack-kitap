-- Collector'ın PostgreSQL istatistiklerini okuyabilmesi için yalnızca izleme yetkisi olan bir kullanıcı.
CREATE USER otel_izleme WITH PASSWORD 'otel_izleme';
GRANT pg_monitor TO otel_izleme;
