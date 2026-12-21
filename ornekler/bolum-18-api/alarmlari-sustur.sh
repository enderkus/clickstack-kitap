#!/usr/bin/env bash
# Bölüm 18: Etiketi verilen alarmları belirli bir süre susturur (ör. planlı dağıtım sırasında).
# Kullanım:
#   ./alarmlari-sustur.sh <etiket> [dakika]     (varsayılan 30 dakika)
#   ./alarmlari-sustur.sh <etiket> kaldir       (susturmayı kaldırır)
set -euo pipefail
cd "$(dirname "$0")"
ETIKET="$1"; SURE="${2:-30}"
IDLER=$(./api.sh GET alerts | jq -r --arg e "$ETIKET" '.data[] | select((.tags // []) | index($e)) | .id')
[ -n "$IDLER" ] || { echo "'$ETIKET' etiketli alarm yok."; exit 0; }
for ID in $IDLER; do
  if [ "$SURE" = kaldir ]; then
    ./api.sh DELETE "alerts/$ID/silenced" >/dev/null
    echo "$ID: susturma kaldırıldı"
  else
    BITIS=$(date -u -d "+$SURE min" +%Y-%m-%dT%H:%M:%S.000Z)
    jq -n --arg t "$BITIS" '{mutedUntil: $t}' | ./api.sh POST "alerts/$ID/silenced" - >/dev/null
    echo "$ID: $BITIS saatine kadar susturuldu"
  fi
done
