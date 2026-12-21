#!/usr/bin/env bash
# Bölüm 3 — Gönderdiğimiz log'u doğrudan ClickHouse tablosunda görür.
# Container içindeki clickhouse-client aracını kullanır.
set -euo pipefail

docker exec clickstack clickhouse-client --query "
  SELECT Timestamp, ServiceName, SeverityText, Body
  FROM otel_logs
  WHERE ServiceName = 'ilk-servisim'
  ORDER BY Timestamp DESC
  LIMIT 10
  FORMAT PrettyCompact"
