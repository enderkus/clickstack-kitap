// Kitapçı vitrini: tarayıcı tarafı. ClickStack tarayıcı SDK'sı burada başlatılır.
import { init, setUser, recordException } from '@clickhouse/clickstack-browser';

init({
  endpoint: '/otel',          // Aynı adresteki Nginx, isteği API anahtarını ekleyerek ClickStack'e iletir
  serviceName: 'kitapci-arayuz',
  serviceVersion: '1.0.0',
  environment: 'gelistirme',
  console: 'info',            // console.log dahil, info ve üstü seviyeleri kaydet
  maskAllText: false,         // Sayfadaki metinler kayıtta görünsün (kişisel veri içermiyor)
  // maskAllInputs varsayılan olarak true: form alanlarına yazılanlar kayıtta maskelenir
});

const api = (yol, secenekler) => fetch(`/api${yol}`, secenekler);
const liste = document.getElementById('kitaplar');
const mesaj = document.getElementById('mesaj');
const goster = (metin, hata = false) => { mesaj.textContent = metin; mesaj.className = hata ? 'hata' : 'tamam'; };

async function kitaplariYukle() {
  const cevap = await api('/');
  const { kitaplar } = await cevap.json();
  liste.innerHTML = '';
  for (const k of kitaplar) {
    const li = document.createElement('li');
    li.innerHTML = `<div><b>${k.ad}</b><br><small>${k.yazar} · ${k.fiyat} TL</small></div>
      <div><button data-ayrinti="${k.id}">Ayrıntı</button> <button data-al="${k.id}">Satın al</button></div>`;
    liste.appendChild(li);
  }
  console.log(`${kitaplar.length} kitap listelendi`);
}

liste.addEventListener('click', async (olay) => {
  const ayrinti = olay.target.dataset.ayrinti;
  const al = olay.target.dataset.al;
  if (ayrinti) {
    const k = await (await api(`/kitap/${ayrinti}`)).json();
    goster(`${k.ad}: stokta ${k.stok} adet var.`);
  }
  if (al) {
    const cevap = await api(`/sepet/${al}?adet=1`, { method: 'POST' });
    if (cevap.ok) {
      goster('Satın alındı, teşekkürler!');
      console.log(`Satış tamamlandı: kitap ${al}`);
    } else {
      goster('Bu kitap stokta kalmadı.', true);
      console.warn(`Satış başarısız: kitap ${al}, HTTP ${cevap.status}`);
    }
  }
});

document.getElementById('giris').addEventListener('click', () => {
  setUser({ id: 'musteri-42', name: 'Ayşe', email: 'ayse@example.com' });
  goster('Hoş geldin, Ayşe!');
});

document.getElementById('bulten').addEventListener('submit', (olay) => {
  olay.preventDefault();
  goster('Bültene kaydoldunuz.');
});

// BİLEREK HATALI: kupon kutusu boşken "kupon" null olur ve .trim() çağrısı hata fırlatır.
// Bölüm 14'te bu hatanın oturum kaydında nasıl göründüğünü inceliyoruz.
document.getElementById('kupon-uygula').addEventListener('click', () => {
  const kutu = document.getElementById('kupon');
  const kupon = kutu.value || null;
  const kod = kupon.trim().toUpperCase();
  goster(`${kod} kuponu uygulandı.`);
});

// Yakalanan bir hatayı elle kaydetmek: rapor yarım saniyede gelmezse vazgeçiyoruz.
// (Rapor servisi 0,5-1,5 saniye sürüyor, yani bu istek neredeyse her zaman zaman aşımına uğrar.)
document.getElementById('rapor').addEventListener('click', async () => {
  try {
    const cevap = await api('/rapor', { signal: AbortSignal.timeout(500) });
    if (!cevap.ok) throw new Error(`Rapor alınamadı: HTTP ${cevap.status}`);
    goster('Rapor hazır.');
  } catch (hata) {
    recordException(hata, { 'app.islem': 'rapor' });
    goster('Rapor şu an alınamıyor.', true);
  }
});

kitaplariYukle();
