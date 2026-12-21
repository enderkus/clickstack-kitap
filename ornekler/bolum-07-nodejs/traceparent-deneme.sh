#!/usr/bin/env bash
# Katalog servisine, trace bağlamını kendimiz uydurduğumuz bir traceparent başlığıyla istek gönderir.
# Servis bu başlığı okuyup kendi span'ini bizim trace'imizin parçası yapmalı.
set -euo pipefail
TRACE_ID=$(openssl rand -hex 16)
EBEVEYN_ID=$(openssl rand -hex 8)
echo "Gönderilen traceparent: 00-${TRACE_ID}-${EBEVEYN_ID}-01"
curl -s -o /dev/null -w "Cevap: %{http_code}\n" \
  -H "traceparent: 00-${TRACE_ID}-${EBEVEYN_ID}-01" \
  http://localhost:5000/kitaplar/1
echo "Birkaç saniye sonra bu trace'i ClickHouse'ta arayın:"
echo "  docker exec clickstack clickhouse-client --query \"SELECT ServiceName, SpanName, TraceId, ParentSpanId FROM otel_traces WHERE TraceId = '${TRACE_ID}' FORMAT Vertical\""
