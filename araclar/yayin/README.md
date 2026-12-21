# Kitabı yayına hazırlamak

`derle.sh`, `kitap/` altındaki Markdown dosyalarından üç çıktı üretir:

| Çıktı | Araç | Nerede? |
|---|---|---|
| Web sitesi | MkDocs Material 9.8.3 | `_yayin/site/` |
| EPUB 3 | Pandoc 3.14.0 | `_yayin/sifirdan-uzmanliga-clickstack.epub` |
| PDF (A4) | Pandoc 3.14.0 + Chromium (Playwright 1.66.1) | `_yayin/sifirdan-uzmanliga-clickstack.pdf` |

PDF ve EPUB, sitenin `indir/` klasörüne de kopyalanır.

```bash
araclar/yayin/derle.sh
```

Yalnızca Docker ve Python 3 gerekir. Bütün araçlar sürümü sabitlenmiş Docker imajlarından gelir. İlk çalıştırma imajları indirir, sonrakiler 30-40 saniye sürer. `_yayin/` klasörü `.gitignore`'dadır.

## Dosyalar

| Dosya | Ne işe yarar? |
|---|---|
| `kitap.json` | Başlık, yazar, sürüm notu, çıktı dosyalarının adı |
| `hazirla.py` | Bölümleri site ve Pandoc için hazırlar. Kaynak dosyalara dokunmaz. |
| `pdf.js` | Kapak görselini ve PDF'i Chromium ile basar, PDF'e yazar bilgisini ekler |
| `derle.sh` | Bütün adımları sırayla çalıştırır |
| `sablon/` | Kapak, künye ve stil dosyaları |
| `yazitipleri/` | Source Serif 4, Source Sans 3, JetBrains Mono (SIL Open Font License 1.1) |

## Nasıl çalışır?

- **Bölüm sırası ve kısımlar** kök `README.md`'deki İçindekiler tablolarından okunur. Yeni bir bölüm eklemek için tabloya bir satır eklemek yeterli.
- **Not kutuları:** `> **Not:**`, `> **Dikkat:**`, `> **İpucu:**` ve `> **Perde arkası:**` ile başlayan alıntılar sitede ve PDF'te renkli kutulara dönüşür.
- **Örnek klasörleri:** Metindeki `` `ornekler/...` `` ve `` `araclar/...` `` yolları, dosya ya da klasör gerçekten varsa GitHub'daki karşılığına bağlanır.
- **Liste girintisi:** GitHub 2-3 boşluklu iç içe listeleri kabul eder, MkDocs'un kullandığı Python-Markdown 4 boşluk ister. `hazirla.py` site kopyasında girintiyi düzeltir.
- **PDF'te geniş kod blokları:** Satırları sayfaya sığmayan blokların yazısı en fazla 6,4 punto'ya kadar küçültülür. Yine sığmayan satırlar kaydırılır.
- **README'de yalnızca GitHub'da görünmesi gereken kısımlar** `<!-- site:atla -->` ile `<!-- /site:atla -->` arasına yazılır. Sitenin ana sayfası README'den üretilirken bu kısım atlanır.

## Yayın

`.github/workflows/yayinla.yml`, `main` dalına her gönderimde `derle.sh`'ı GitHub Actions'ta çalıştırır ve `_yayin/site/` klasörünü GitHub Pages'e yükler. Elle başlatmak için:

```bash
gh workflow run yayinla.yml
```

> **Not:** Material for MkDocs'un geliştiricileri, projenin 5 Mayıs 2027'de bakım dışı kalacağını ve yerini aynı ekibin geliştirdiği Zensical'ın alacağını duyurdu. Sürüm sabit olduğu için derleme o tarihten sonra da çalışır. Zensical aynı `mkdocs.yml` dosyasını okuyabiliyor, yani ileride geçiş için büyük bir değişiklik gerekmeyecek.
