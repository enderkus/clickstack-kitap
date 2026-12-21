# Yazım Kılavuzu

Bu dosya kitabın okuyucusu için değil, yazarları içindir. Bölümler ve onlara dayanan videolar arasında dil ve terim birliğini korumak için buradaki kurallara uyun.

## Temel ilkeler

1. **Denenmemiş bilgi yazılmaz.** Her komut, test edilen sürümde çalıştırılır. Çıktılar gerçek çıktılardır. Belgeyle çalışan sistem çelişirse sistemin davranışı yazılır ve fark not edilir.
2. **Kaynağı belli olmayan iddia yazılmaz.** Performans, sıkıştırma oranı gibi rakamlar ya kendi ölçümümüzdür ya da kaynağı açıkça belirtilir ("ClickHouse belgelerine göre ...").
3. **Yalın dil.** Kısa cümleler. Bir paragrafta tek fikir. Gereksiz sıfat ve abartı kullanılmaz ("muhteşem", "inanılmaz hızlı" gibi).
4. **Betimleme ölçülü kullanılır.** Yeni bir kavram ilk kez anlatılırken gündelik hayattan bir benzetme kullanılabilir. Benzetme bir iki cümleyi geçmez ve sonra teknik tanım verilir.
5. **Okura "siz" diye hitap edilir.** Birlikte yapılan adımlarda "biz" kullanılır: "Şimdi ilk log'umuzu gönderelim."

## Bölüm yapısı

Her bölüm şu iskeleti izler:

1. Başlık: `# Bölüm N — Başlık`
2. Kısa giriş paragrafı ve **"Bu bölümde"** listesi
3. Bölümün örnek klasörü (varsa): `ornekler/bolum-NN-.../`
4. Konu başlıkları (`##`, `###`)
5. Uygulamalı adımlar: komut bloğu ve hemen ardından **beklenen çıktı**
6. Kutular, alıntı biçiminde:
   - `> **Not:**` ek bilgi
   - `> **Dikkat:**` veri kaybı, güvenlik ya da sık yapılan hata
   - `> **İpucu:**` zaman kazandıran pratik bilgi
   - `> **Perde arkası:**` arka planda olanı anlatan isteğe bağlı derinlik
7. `## Özet` madde listesi
8. `## Kendinizi sınayın` (3-5 soru; cevaplar bölüm metninde bulunur)

## Terimler

Sektörde yerleşmiş İngilizce terimler korunur. İlk geçtiği yerde Türkçe açıklaması verilir. Ekler kesme işaretiyle, okunuşa göre eklenir.

| İngilizce | Kitapta | Ek örneği |
|---|---|---|
| observability | gözlemlenebilirlik | |
| monitoring | izleme | |
| log | log | log'lar, log'u |
| metric | metrik | metrikler |
| trace | trace | trace'ler, trace'i |
| span | span | span'ler, span'i |
| dashboard | dashboard | dashboard'lar |
| alert | alarm | alarmlar |
| collector | Collector (bileşen adı olarak büyük harf) | Collector'a, Collector'ı |
| attribute | attribute (öznitelik) | attribute'lar |
| resource (OTel) | resource | resource'u |
| source (arayüzdeki veri kaynağı) | kaynak (source) | |
| ingestion | veri alımı (ingestion) | |
| instrumentation | enstrümantasyon | |
| endpoint | uç nokta (endpoint) | |
| pipeline | pipeline | pipeline'lar |
| sampling | örnekleme | |
| severity | seviye | |
| timestamp | zaman damgası | |
| wide event | geniş olay (wide event) | |
| cardinality | kardinalite | |
| retention | saklama süresi | |
| container / image | container / imaj | container'ı, imajı |
| query | sorgu | |
| session replay | oturum kaydı (session replay) | |

Ürün adlarının ekleri: ClickStack'i, ClickStack'te · ClickHouse'u, ClickHouse'ta · OpenTelemetry'yi, OpenTelemetry'de · Docker'ı, Docker'da · MongoDB'yi, MongoDB'de · OTLP'yi, OTLP'de.

Arayüzdeki menü ve düğme adları **İngilizce ve kalın** yazılır, çünkü okur ekranda onları görecek: **Search**, **Team settings**, **Add data**.

## Kod ve komutlar

- Kabuk komutları `bash` bloğunda verilir. Çıktılar ayrı bir `text` bloğunda gösterilir.
- Kitaptaki komut, `ornekler/` altındaki betiğin birebir aynısıdır. Betik değişirse metin de güncellenir.
- Sürümler sabitlenir (`2.49.0`). `latest` etiketi kullanılmaz.
- Gizli bilgiler (API anahtarı vb.) ekran görüntülerinde bulanıklaştırılır.

## Ekran görüntüleri

- `araclar/ekran-goruntusu/` altındaki Playwright betikleriyle üretilir. Elle çekilmez, böylece yeni sürümde aynı görüntüler yeniden üretilebilir.
- Dosya adı: `kitap/gorseller/bolum-NN/SS-kisa-aciklama.png`
- 1440×900 çözünürlük, açık tema.
