# Ek C — Kaynaklar ve İleri Okuma

Kitap boyunca resmî belgelerle çalışan sistem arasında fark gördüğümüz her yerde farkı not ettik. Aşağıdaki kaynakları okurken de aynı tutumu öneriyoruz: belgeler değerli bir başlangıç noktası, ama son söz sizin kurulumunuzda yaptığınız denemenin. Bağlantıları Aralık 2026'da kontrol ettik.

## ClickStack

| Kaynak | Adres | Ne zaman bakılır? |
|---|---|---|
| ClickStack belgeleri | https://clickhouse.com/docs/use-cases/observability/clickstack | Her konunun resmî anlatımı |
| Üretime geçiş sayfası | https://clickhouse.com/docs/clickstack/managing/production | Ağ, oturum anahtarı, ClickHouse kullanıcıları (Bölüm 15, 19) |
| Saklama süresi (TTL) | https://clickhouse.com/docs/clickstack/managing/ttl | Bölüm 16 |
| Helm ile kurulum | https://clickhouse.com/docs/clickstack/deployment/helm | Bölüm 17. Şablonun sürümünü kontrol edin |
| REST API başvurusu | https://clickhouse.com/docs/clickstack/api-reference | Bölüm 18 |
| MCP sunucusu | https://clickhouse.com/docs/clickstack/mcp | Bölüm 18 |
| Belgelerin makine okunur dizini | https://clickhouse.com/docs/llms.txt | Belgeleri bir yapay zekâ asistanına okutmak için |
| Kaynak kodu (HyperDX) | https://github.com/hyperdxio/hyperdx | Belgelerde olmayan bir davranışın nedenini aramak, sürüm notları, OpenAPI tanımı (`packages/api/openapi.json`) |
| Helm şablonları | https://github.com/ClickHouse/ClickStack-helm-charts | `UPGRADE.md`, `SECURITY.md`, varsayılan değerler |
| All-in-one imajı | https://hub.docker.com/r/clickhouse/clickstack-all-in-one | Sürüm etiketleri |
| Terraform sağlayıcısı | https://registry.terraform.io/providers/ClickHouse/clickhouse/latest/docs | `clickhouse_clickstack_*` kaynakları (Bölüm 18) |
| Tarayıcı SDK'sı | https://www.npmjs.com/package/@clickhouse/clickstack-browser | Bölüm 14 |

## OpenTelemetry

| Kaynak | Adres | Ne zaman bakılır? |
|---|---|---|
| OpenTelemetry belgeleri | https://opentelemetry.io/docs/ | Dil SDK'ları, kavramlar (Bölüm 4, 6, 7) |
| Anlamsal kurallar | https://opentelemetry.io/docs/specs/semconv/ | Attribute adları: `http.response.status_code`, `service.name`... |
| Collector belgeleri | https://opentelemetry.io/docs/collector/ | Alıcı, işlemci, dışa aktarıcı (Bölüm 8) |
| Collector eklentileri | https://github.com/open-telemetry/opentelemetry-collector-contrib | Her bileşenin `README.md`'si ve değişiklik günlüğü |

## ClickHouse

| Kaynak | Adres | Ne zaman bakılır? |
|---|---|---|
| ClickHouse belgeleri | https://clickhouse.com/docs | SQL, tablo motorları, ayarlar (Bölüm 5, 16) |
| Yedek ve geri yükleme | https://clickhouse.com/docs/operations/backup | `BACKUP` ve `RESTORE` (Bölüm 16, 19) |

## Diğer

| Kaynak | Adres | Ne zaman bakılır? |
|---|---|---|
| Model Context Protocol | https://modelcontextprotocol.io/ | MCP'nin kendisi (Bölüm 18) |
| MongoDB güvenlik kontrol listesi | https://www.mongodb.com/docs/manual/administration/security-checklist/ | ClickStack belgelerinin MongoDB için önerdiği liste |
| kind | https://kind.sigs.k8s.io/ | Yerel Kubernetes kümesi (Bölüm 17) |
| Helm | https://helm.sh/docs/ | Bölüm 17 |

## Okumaya devam ederken

- **Sürüm notlarını takip edin.** ClickStack ayda birkaç sürüm çıkarıyor. Kitapta gözlediğimiz bazı sorunlar (örneğin olay desenlerindeki Türkçe karakter sorunu ya da arayüzün materyalize sütunları kendiliğinden kullanmaması) sonraki sürümlerde düzelmiş olabilir. Yeni bir sürüme geçtiğinizde ilgili bölümdeki denemeyi tekrarlayın.
- **Kaynak koduna bakmaktan çekinmeyin.** Belgelerde yazmayan bir davranışın nedenini çoğu zaman kaynak kodunda birkaç dakikada bulabilirsiniz. Bölüm 18'deki REST API şemasını bu yolla, sürüm etiketindeki OpenAPI dosyasından okuduk.
- **Ölçün.** Bölüm 16'da gördüğümüz gibi, en güvenilir rakam kendi verinizle yaptığınız ölçümdür.
