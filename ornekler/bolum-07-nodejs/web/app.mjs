// Kitapçı uygulamasının web servisi: kullanıcıdan gelen istekleri karşılar,
// kitap bilgileri için katalog servisini (Bölüm 6) çağırır.
// Bu dosyada da OpenTelemetry kodu yok; tek istisna aşağıdaki "sepet tutarı" span'i.
import express from 'express';
import pino from 'pino';
import { trace } from '@opentelemetry/api';

const log = pino();
const tracer = trace.getTracer('web.sepet');
const KATALOG = process.env.KATALOG_URL ?? 'http://katalog:5000';
const app = express();

async function katalog(yol, secenekler) {
  const cevap = await fetch(KATALOG + yol, secenekler);
  return { durum: cevap.status, veri: await cevap.json().catch(() => null) };
}

app.get('/', async (req, res) => {
  const { veri } = await katalog('/kitaplar');
  log.info({ kitap_sayisi: veri.length }, 'Ana sayfa gösterildi');
  res.json({ magaza: 'Kitapçı', kitaplar: veri });
});

app.get('/kitap/:id', async (req, res) => {
  const { durum, veri } = await katalog(`/kitaplar/${req.params.id}`);
  if (durum === 404) log.warn({ kitap_id: req.params.id }, 'Olmayan bir kitap istendi');
  res.status(durum).json(veri ?? { hata: 'kitap bulunamadı' });
});

app.post('/sepet/:id', async (req, res) => {
  const adet = Number(req.query.adet ?? 1);
  const { veri: kitap } = await katalog(`/kitaplar/${req.params.id}`);
  // Elle eklenen bir span: sepet tutarını hesaplamak
  const tutar = tracer.startActiveSpan('sepet tutarı hesapla', (span) => {
    const sonuc = kitap.fiyat * adet;
    span.setAttribute('sepet.adet', adet);
    span.setAttribute('sepet.tutar', sonuc);
    span.end();
    return sonuc;
  });
  const satislar = [];
  for (let i = 0; i < adet; i++) {
    const { durum, veri } = await katalog(`/kitaplar/${req.params.id}/satin-al`, { method: 'POST' });
    if (durum !== 200) {
      log.warn({ kitap_id: req.params.id, durum }, 'Satın alma tamamlanamadı');
      return res.status(durum).json(veri);
    }
    satislar.push(veri);
  }
  log.info({ kitap: kitap.ad, adet, tutar }, 'Sepet onaylandı');
  res.json({ kitap: kitap.ad, adet, tutar, kalan_stok: satislar.at(-1).kalan_stok });
});

app.get('/rapor', async (req, res) => {
  const { veri } = await katalog('/yavas');
  res.json(veri);
});

app.get('/saglik', (req, res) => res.send('ok'));

app.listen(3000, () => log.info('Web servisi 3000 portunda dinliyor'));
