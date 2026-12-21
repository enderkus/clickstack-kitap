# Bölüm 18 — ClickStack'i Kodla Yönetmek: REST API, Terraform ve MCP

ClickStack'i arayüze tıklamadan yönetmenin üç yolu: REST API (v2), Terraform sağlayıcısı ve yapay zekâ asistanları için MCP sunucusu.

| Dosya | Ne işe yarar? |
|---|---|
| `api.sh` | REST API'ye istek gönderen küçük yardımcı. Diğer betikler bunu kullanır. |
| `grafik-verisi.sh` | `charts/series`: son bir saatte servis başına span sayısı ve ortalama süre. |
| `hata-sayisi.sh` | `charts/series`: 5 dakikalık dilimlerde servis başına hatalı span sayısı. |
| `ara.sh` | `search`: Lucene filtresine uyan ham span kayıtları. |
| `dashboard.json` | API ile kurulacak dashboard'un tanımı (`TRACES` yer tutucusuyla). |
| `dashboard-yukle.sh` | `dashboard.json`'ı doğrular; aynı adda dashboard varsa günceller, yoksa oluşturur. |
| `alarmlari-sustur.sh` | Bir etiketi taşıyan alarmları belirli bir süre susturur ya da susturmayı kaldırır. |
| `mcp.sh` | MCP sunucusuna curl ile JSON-RPC isteği gönderir (`initialize`, `tools/list`, `tools/call`). |
| `terraform/main.tf` | Terraform ile bir webhook, bir dashboard ve bir karo alarmı. |

## Hazırlık

```bash
# ClickStack'i REST API portu (8000) yayınlanmış olarak yeniden oluşturun
cd ../bolum-03-ilk-kurulum
docker rm -f clickstack
WEBHOOK_HOSTNAME_ALLOWLIST=webhook-alici API_PORTU=8000 ./baslat.sh
cd ../bolum-18-api

# Team settings > API keys > Personal access key
export CLICKSTACK_ERISIM_ANAHTARI=<kişisel-erişim-anahtarınız>
```

Gereken araçlar: `curl`, `jq` (1.8.1 ile denendi), Terraform 1.17.3 (yalnızca `terraform/` için).

## REST API

```bash
./api.sh GET sources | jq -r '.data[] | "\(.id)  \(.kind)  \(.name)"'
./grafik-verisi.sh | jq .
./hata-sayisi.sh
./ara.sh 'SpanAttributes.http.response.status_code:404'
./dashboard-yukle.sh            # ikinci çalıştırmada aynı dashboard'u günceller
./alarmlari-sustur.sh terraform 30
./alarmlari-sustur.sh terraform kaldir
```

## Terraform

```bash
cd terraform
export TF_VAR_clickstack_erisim_anahtari="$CLICKSTACK_ERISIM_ANAHTARI"
terraform init
terraform plan
terraform apply
terraform destroy               # temizlik
```

`terraform.tfstate` dosyaları ve `.terraform/` klasörü `.gitignore`'dadır. `.terraform.lock.hcl` sağlayıcı sürümünü sabitler, depoya konur.

## MCP

```bash
./mcp.sh initialize | jq '.result.serverInfo'
./mcp.sh tools/list | jq -r '.result.tools[].name'
./mcp.sh tools/call clickstack_list_sources | jq -r '.result.content[0].text'
```

## Temizlik

```bash
ID=$(./api.sh GET dashboards | jq -r '.data[] | select(.name == "Kitapçı — API ile oluşturuldu") | .id')
./api.sh DELETE "dashboards/$ID"
```
