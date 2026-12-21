// Bölüm 14 ekran görüntüleri: oturum listesi, oynatıcı, olay listesi, tıklamadan veritabanına trace, maskeleme.
// Önce bolum-14-kullanici.js ile iki oturum üretilmiş olmalı: biri giriş yapmış (ayse@example.com), biri anonim.
const fs = require('fs');
const { UI, tarayici, girisYap } = require('./ortak');
const DIZIN = '/gorseller/bolum-14';
fs.mkdirSync(DIZIN, { recursive: true });

(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  const sources = await (await page.request.get(UI + '/api/sources')).json();
  const id = k => { const s = sources.find(s => s.kind === k); return s.id || s._id; };
  const satirlar = page.locator('[data-testid^=session-event-row-]');
  const oturumuAc = async ad => {
    await page.goto(`${UI}/sessions`, { waitUntil: 'networkidle' }); await page.waitForTimeout(2500);
    await page.getByText(ad).first().click(); await page.waitForTimeout(5000);
  };

  // 1) Oturum listesi
  await page.goto(`${UI}/sessions`, { waitUntil: 'networkidle' }); await page.waitForTimeout(3000);
  await page.screenshot({ path: `${DIZIN}/01-oturum-listesi.png` });

  // 2) Oynatıcı: TypeError anına git
  await oturumuAc('ayse@example.com');
  await satirlar.filter({ hasText: 'TypeError' }).first().locator('[class*=eventRowTimestamp]').click();
  await page.waitForTimeout(3000);
  await page.screenshot({ path: `${DIZIN}/02-oynatici.png` });

  // 3) Bütün olaylar
  await page.getByText('All Events', { exact: true }).click(); await page.waitForTimeout(2000);
  await page.screenshot({ path: `${DIZIN}/03-tum-olaylar.png` });
  await page.getByText('Highlighted', { exact: true }).click(); await page.waitForTimeout(1500);

  // 4) Hata ayrıntısı
  await satirlar.filter({ hasText: 'TypeError' }).first().locator('[class*=eventRowContent]').click();
  await page.waitForTimeout(3000);
  await page.screenshot({ path: `${DIZIN}/04-hata-ayrintisi.png` });

  // 5) 409 isteği: tıklamadan veritabanına
  await oturumuAc('ayse@example.com');
  await satirlar.filter({ hasText: '409' }).first().locator('[class*=eventRowContent]').click();
  await page.waitForTimeout(4000);
  await page.screenshot({ path: `${DIZIN}/05-tiklamadan-veritabanina.png` });

  // 6) Varsayılan maskeleme: anonim oturum
  await oturumuAc('Anonymous Session');
  await satirlar.filter({ hasText: 'TypeError' }).first().locator('[class*=eventRowTimestamp]').click();
  await page.waitForTimeout(3000);
  await page.screenshot({ path: `${DIZIN}/06-maskeli-oturum.png` });

  // 7) Trace'ten oturuma: arka uçtaki 409 hatası
  await page.goto(`${UI}/search?source=${id('trace')}&where=${encodeURIComponent('ServiceName:"web" SpanName:"POST /sepet/:id" SpanAttributes.http.response.status_code:409')}&whereLanguage=lucene&from=${Date.now() - 20 * 60000}&to=${Date.now()}&isLive=false`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(3000);
  await page.locator('table tbody tr').first().click(); await page.waitForTimeout(3000);
  await page.getByText('Session Replay', { exact: true }).first().click(); await page.waitForTimeout(5000);
  await page.screenshot({ path: `${DIZIN}/07-trace-ten-oturuma.png` });
  console.log((await page.locator('body').innerText()).slice(-600));

  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
