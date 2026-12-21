#!/usr/bin/env bash
# Bölüm 18: ClickStack MCP sunucusuyla "elle" konuşmak (JSON-RPC, Streamable HTTP).
# Bir yapay zekâ asistanının arka planda yaptığını curl ile adım adım görmek içindir.
# Kullanım:
#   ./mcp.sh initialize
#   ./mcp.sh tools/list
#   ./mcp.sh tools/call clickstack_list_sources '{}'
#   ./mcp.sh tools/call clickstack_service_health '{"sourceId":"..."}'
set -euo pipefail
: "${CLICKSTACK_ERISIM_ANAHTARI:?Önce Personal access key değerini bu değişkene koyun}"
MCP="${CLICKSTACK_MCP:-http://localhost:8080/api/mcp}"
YONTEM="$1"
case "$YONTEM" in
  initialize)
    PARAMS='{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"kitap-curl","version":"1.0"}}' ;;
  tools/call)
    PARAMS=$(jq -n --arg ad "$2" --argjson arg "${3:-{\}}" '{name: $ad, arguments: $arg}') ;;
  *)
    PARAMS='{}' ;;
esac
jq -n --arg y "$YONTEM" --argjson p "$PARAMS" '{jsonrpc: "2.0", id: 1, method: $y, params: $p}' \
| curl -sS -X POST "$MCP" \
    -H "Authorization: Bearer $CLICKSTACK_ERISIM_ANAHTARI" \
    -H 'Content-Type: application/json' \
    -H 'Accept: application/json, text/event-stream' \
    -H 'MCP-Protocol-Version: 2025-06-18' \
    --data-binary @- \
| sed -n 's/^data: //p'     # yanıt Server-Sent Events biçiminde gelir; JSON "data:" satırındadır
