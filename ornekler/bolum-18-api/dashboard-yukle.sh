#!/usr/bin/env bash
# Bölüm 18: dashboard.json dosyasını ClickStack'e yükler.
# Aynı adda bir dashboard varsa günceller (PUT), yoksa oluşturur (POST). Önce doğrular.
# Kullanım: ./dashboard-yukle.sh [dosya.json]
set -euo pipefail
# Verilen dosya yolunu, betiğin klasörüne geçmeden önce tam yola çevir
if [ -n "${1:-}" ]; then DOSYA="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; fi
cd "$(dirname "$0")"
DOSYA="${DOSYA:-dashboard.json}"
TRACES=$(./api.sh GET sources | jq -r '.data[] | select(.kind == "trace") | .id')
# Dosyadaki "TRACES" yer tutucusunu gerçek kaynak kimliğiyle değiştir
GOVDE=$(jq --arg k "$TRACES" '(.tiles[].config | select(.sourceId == "TRACES") | .sourceId) |= $k' "$DOSYA")
AD=$(jq -r .name <<<"$GOVDE")

echo "1) Doğrulama:"
jq -c . <<<"$GOVDE" | ./api.sh POST dashboards/validate - | jq -c "{valid, errors}"

ID=$(./api.sh GET dashboards | jq -r --arg ad "$AD" '.data[] | select(.name == $ad) | .id' | head -1)
if [ -n "$ID" ]; then
  echo "2) '$AD' zaten var ($ID), güncelleniyor:"
  jq -c . <<<"$GOVDE" | ./api.sh PUT "dashboards/$ID" - | jq -c '.data | {id, name, karo: (.tiles | length)}'
else
  echo "2) '$AD' oluşturuluyor:"
  jq -c . <<<"$GOVDE" | ./api.sh POST dashboards - | jq -c '.data | {id, name, karo: (.tiles | length)}'
fi
