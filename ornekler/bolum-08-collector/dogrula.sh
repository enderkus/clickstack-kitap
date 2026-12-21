#!/usr/bin/env bash
# Ajan yapılandırmasını, Collector'ı başlatmadan doğrular (yazım hataları, bilinmeyen alanlar).
set -euo pipefail
cd "$(dirname "$0")"
GECICI=$(mktemp -d)
docker run --rm \
  -v "$PWD/ajan/config.yaml:/etc/otelcol-contrib/config.yaml:ro" \
  -v "$GECICI:/var/lib/otelcol/kuyruk" -v /:/hostfs:ro \
  -e CLICKSTACK_API_KEY=dogrulama \
  otel/opentelemetry-collector-contrib:0.167.0 validate --config=/etc/otelcol-contrib/config.yaml \
  && echo "Yapılandırma geçerli."
rm -rf "$GECICI"
