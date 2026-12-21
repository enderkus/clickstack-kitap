# Bölüm 18: Kitapçı dashboard'u, bir webhook ve bir karo alarmı — Terraform ile.
# Çalıştırma:
#   export TF_VAR_clickstack_erisim_anahtari=<Personal access key>
#   terraform init && terraform plan && terraform apply

terraform {
  required_version = ">= 1.11"
  required_providers {
    clickhouse = {
      source  = "ClickHouse/clickhouse"
      version = "3.53.0"
    }
  }
}

variable "clickstack_adres" {
  description = "ClickStack API'sinin taban adresi (arka uç, 8000 numaralı port)"
  type        = string
  default     = "http://localhost:8000"
}

variable "clickstack_erisim_anahtari" {
  description = "Team Settings > API keys > Personal access key"
  type        = string
  sensitive   = true
}

# Kendi sunucunuzdaki ClickStack için yalnızca bu iki ayar yeterli;
# ClickHouse Cloud bilgileri (organization_id, token_key...) gerekmez.
provider "clickhouse" {
  clickstack_endpoint = var.clickstack_adres
  clickstack_api_key  = var.clickstack_erisim_anahtari
}

# Kaynak kimliğini elle yazmak yerine adıyla bul
data "clickhouse_clickstack_source" "traces" {
  name = "Traces"
  kind = "trace"
}

resource "clickhouse_clickstack_webhook" "alici" {
  name        = "Terraform alıcısı"
  service     = "generic"
  url         = "http://webhook-alici:9000/terraform"
  description = "Bölüm 13'teki yerel alıcı; Terraform ile tanımlandı"
}

resource "clickhouse_clickstack_dashboard" "kitapci" {
  dashboard_json = jsonencode({
    name = "Kitapçı — Terraform"
    tags = ["bolum-18", "terraform"]
    tiles = [
      {
        name = "Servis başına istek"
        x    = 0, y = 0, w = 16, h = 6
        config = {
          displayType = "line"
          sourceId    = data.clickhouse_clickstack_source.traces.id
          groupBy     = "ServiceName"
          select = [{
            aggFn         = "count"
            where         = "SpanKind:Server"
            whereLanguage = "lucene"
            alias         = "istek"
          }]
        }
      },
      {
        name = "Hatalı span"
        x    = 16, y = 0, w = 8, h = 6
        config = {
          displayType = "number"
          sourceId    = data.clickhouse_clickstack_source.traces.id
          select = [{
            aggFn         = "count"
            where         = "StatusCode:Error"
            whereLanguage = "lucene"
            alias         = "hata"
          }]
        }
      }
    ]
  })
}

# Karo alarmı: karo kimliğini sunucu atar; tile_ids haritasından adıyla alınır.
resource "clickhouse_clickstack_alert" "hata_artisi" {
  source       = "tile"
  dashboard_id = clickhouse_clickstack_dashboard.kitapci.id
  tile_id      = clickhouse_clickstack_dashboard.kitapci.tile_ids["Hatalı span"]

  channels = [{
    type       = "webhook"
    webhook_id = clickhouse_clickstack_webhook.alici.id
  }]

  threshold      = 50
  threshold_type = "above"
  interval       = "5m"
  name           = "Kitapçı: 5 dakikada 50'den fazla hatalı span"
}

output "dashboard_id" {
  value = clickhouse_clickstack_dashboard.kitapci.id
}

output "karo_kimlikleri" {
  value = clickhouse_clickstack_dashboard.kitapci.tile_ids
}
