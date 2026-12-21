#!/bin/bash
# ClickHouse ilk kez başlarken bir kez çalışır (/docker-entrypoint-initdb.d).
# Veritabanını ve en az yetkiyle iki kullanıcı oluşturur.
set -euo pipefail

clickhouse client --user "$CLICKHOUSE_USER" --password "$CLICKHOUSE_PASSWORD" --multiquery <<SQL
CREATE DATABASE IF NOT EXISTS otel;

-- Collector: tabloları oluşturur ve veri yazar
CREATE USER IF NOT EXISTS clickstack_ingest IDENTIFIED WITH sha256_password BY '${CH_INGEST_SIFRE}';
GRANT SELECT, INSERT, CREATE DATABASE, CREATE TABLE, CREATE VIEW, ALTER SETTINGS ON otel.* TO clickstack_ingest;

-- Arayüz: yalnızca okur. readonly = 2: sorgu ayarlarını değiştirebilir ama veri yazamaz.
CREATE USER IF NOT EXISTS clickstack_ui IDENTIFIED WITH sha256_password BY '${CH_UI_SIFRE}' SETTINGS readonly = 2;
GRANT SELECT ON otel.* TO clickstack_ui;
SQL

echo "otel veritabanı, clickstack_ingest ve clickstack_ui kullanıcıları oluşturuldu."
