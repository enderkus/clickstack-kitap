# Önsöz

Bir yazılım canlıya çıktığı gün, onu yazan ekibin elinden bir ölçüde çıkar. Artık gerçek kullanıcılar, beklenmedik veriler, yavaşlayan ağlar ve gece yarısı dolan disklerle karşı karşıyadır. O andan sonra "Sistem şu an ne yapıyor?" sorusunun cevabını bilmek, yazılımı yazmak kadar önemli hale gelir.

Bu kitap o soruyu cevaplamanın açık kaynak bir yolunu anlatıyor: **ClickStack**. ClickStack, ClickHouse veritabanının üzerine kurulu bir gözlemlenebilirlik platformu. Log'larınızı, metriklerinizi, trace'lerinizi ve kullanıcı oturumlarınızı tek bir yerde toplar, aramanıza, görselleştirmenize ve alarm kurmanıza izin verir.

## Bu kitap kimin için?

- Sistemlerini izlemek isteyen ama nereden başlayacağını bilmeyen **yazılımcılar**
- Mevcut izleme araçlarına açık kaynak bir alternatif arayan **sistem yöneticileri ve DevOps mühendisleri**
- Elasticsearch, Grafana, Datadog gibi araçları bilen ve ClickStack'in nerede durduğunu merak eden **SRE'ler**
- Gözlemlenebilirlik konusunda Türkçe, sıfırdan başlayan bir kaynak arayan **öğrenciler**

Temel bir terminal kullanımı ve Docker ile bir container çalıştırmış olmak yeterli. Gerisini birlikte öğreneceğiz.

## Bu kitabı nasıl okumalı?

Kitap dört kısımdan oluşuyor ve her kısım bir öncekinin üzerine kuruluyor:

1. **Başlangıç:** Kavramlar, ClickStack'in parçaları, ilk kurulum ve OpenTelemetry.
2. **Veriyi İçeri Almak:** Uygulamalardan, sunuculardan ve hazır yazılımlardan veri toplamak.
3. **Veriden Anlam Çıkarmak:** Arama, trace analizi, dashboard'lar ve alarmlar.
4. **Üretime Hazırlık ve Uzmanlık:** Kalıcı kurulum, performans, Kubernetes, otomasyon ve sorun giderme.

İlk kez okuyorsanız bölümleri sırayla izlemenizi öneririz. Sonraki bölümler, önceki bölümlerde kurduğumuz ortamı ve gönderdiğimiz verileri kullanıyor.

Kitabı okurken komutları kendiniz çalıştırın. Gözlemlenebilirlik, okuyarak değil ekrana bakarak öğrenilen bir konu. Bir sorgunun ne döndüreceğini tahmin etmek ve sonra çalıştırıp görmek, herhangi bir açıklamadan daha kalıcıdır.

## Bu kitaba nasıl güvenebilirsiniz?

Teknik kitapların en büyük sorunu, yazıldıktan kısa süre sonra eskimeleri ve bazen hiç denenmemiş komutlar içermeleridir. Bu kitapta iki kural uyguladık:

- **Her komut çalıştırıldı.** Kitaptaki çıktılar, belirtilen sürümlerde aldığımız gerçek çıktılardır. Ekran görüntüleri elle değil, betiklerle üretildi. Bu sayede yeni bir sürüm çıktığında hepsi yeniden üretilebilir.
- **Belgeyle sistem çeliştiğinde sistemi yazdık.** Resmî belgelerde yazanla çalışan yazılımın davranışı arasında fark bulduğumuz yerleri açıkça belirttik.

Test ettiğimiz sürümler deponun ana sayfasındaki `README.md` dosyasında listelendi.

Hazırsanız başlayalım.
