# Bölüm 12 — Dashboard'lar

Bu klasör, kitabın 12. bölümünde kullanılan dosyaları içerir.

| Dosya | Ne işe yarar? |
|---|---|
| `satis-yap.sh` | Kitapçı uygulamasında bilinen sayıda (12) satış yapar. Bölüm 9'daki yığının çalışıyor olması gerekir. |
| `panolar/demo-magaza.json` | Demo Mağaza dashboard'u: istek, hata yüzdesi, p95, ödeme tutarı, sürüm karşılaştırması, en yavaş uç noktalar, son hatalar. |
| `panolar/kitapci-altyapi.json` | Kitapçı dashboard'u: satışlar (log, metrik ve SQL ile), PostgreSQL bağlantı sayısı (SQL), CPU ve bellek kullanımı. |

## Kullanım

```bash
# Ön koşullar: ClickStack, Bölüm 9 yığını, Bölüm 8 ajanı (sunucu metrikleri için)
export CLICKSTACK_API_KEY=...
(cd ../bolum-09-entegrasyonlar && docker compose up -d)
(cd ../bolum-08-collector && docker compose up -d)
(cd ../ortak/demo-magaza && ./yenile.sh)

./satis-yap.sh
```

Ardından ClickStack arayüzünde **Dashboards → Import** ile `panolar/` altındaki JSON dosyalarını içe aktarın.

## Test edilen sürümler

ClickStack 2.49.0 (ClickHouse 26.10.3.7), OpenTelemetry Collector Contrib 0.167.0.

## Kitapta anlatılan bulgular

- Grafik oluşturucu kümülatif sayaçlarda (`sum`, monoton) seçili aralıktaki her serinin ilk noktasını hesaba katmaz. 12 satışlık testte `kitapci.satis` metriğinin Sum'ı 8 çıktı. `Satılan kitaplar (SQL)` kutusu doğru sonucu (12) verir.
- Metrik serilerinde sütun ifadesi (`Value * 100` gibi) dikkate alınmıyor. Birim dönüşümü için sayı biçimlendirme (`numberFormat`) kullanılmalı.
- İçe aktarma, hatalı JSON'da yalnızca "Invalid input" der. Markdown kutularında da `source` alanı zorunludur.
