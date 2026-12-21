// Bölüm 3 ekran görüntüleri.
// Aşama "kayit": hesap oluşturur, ilk ekranı ve API anahtarı penceresini çeker, anahtarı yazdırır.
// Aşama "arama": test log'u gönderildikten sonra Search ekranında arar.
const fs = require('fs');
const { UI, tarayici, girisYap } = require('./ortak');
const DIZIN = '/gorseller/bolum-03';
fs.mkdirSync(DIZIN, { recursive: true });

// Ekran görüntüsünde API anahtarını bulanıklaştırır (iyi bir alışkanlık).
async function anahtariGizle(page) {
  await page.addStyleTag({ content: '.kitap-gizli{filter:blur(6px)}' });
  await page.evaluate(() => {
    const re = /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/;
    document.querySelectorAll('[role=dialog] *').forEach(el => {
      if (el.children.length === 0 && re.test(el.textContent)) el.classList.add('kitap-gizli');
      if ((el.tagName === 'INPUT') && re.test(el.value)) el.classList.add('kitap-gizli');
    });
  });
}

(async () => {
  const asama = process.argv[2] || 'kayit';
  const { browser, context, page } = await tarayici();
  if (asama === 'kayit') {
    await girisYap(page, context, { ekranGoruntusu: { kayit: `${DIZIN}/01-kayit-ekrani.png`, kayitDolu: `${DIZIN}/02-kayit-dolu.png` } });
    await page.waitForTimeout(1500);
    await page.screenshot({ path: `${DIZIN}/03-ilk-ekran-search.png` });
    await page.getByRole('button', { name: 'Add data' }).first().click();
    await page.waitForSelector('[role=dialog]');
    await page.waitForTimeout(800);
    await anahtariGizle(page);
    await page.screenshot({ path: `${DIZIN}/04-add-data-api-anahtari.png` });
    const team = await (await page.request.get(UI + '/api/team')).json();
    console.log('API_KEY=' + team.apiKey);
  } else if (asama === 'takim') {
    await girisYap(page, context);
    await page.goto(`${UI}/team`, { waitUntil: 'networkidle' });
    await page.waitForTimeout(1000);
    await page.screenshot({ path: `${DIZIN}/07-team-settings-sources.png` });
    await page.getByRole('link', { name: 'API keys' }).click();
    await page.waitForTimeout(1500);
    // Bu sayfadaki anahtarları da bulanıklaştır
    await page.addStyleTag({ content: '.kitap-gizli{filter:blur(6px)}' });
    await page.evaluate(() => {
      const re = /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/;
      document.querySelectorAll('main *, body *').forEach(el => {
        if (el.children.length === 0 && re.test(el.textContent)) el.classList.add('kitap-gizli');
        if (el.tagName === 'INPUT' && re.test(el.value)) el.classList.add('kitap-gizli');
      });
    });
    await page.screenshot({ path: `${DIZIN}/08-team-settings-api-keys.png` });
    console.log(await page.evaluate(() => document.querySelector('main')?.innerText.replace(/[0-9a-f-]{36}/g, '<ANAHTAR>').slice(0, 1500) || document.body.innerText.slice(0, 1500)));
  } else if (asama === 'arama') {
    await girisYap(page, context);
    const where = encodeURIComponent('"Merhaba ClickStack"');
    await page.goto(`${UI}/search?where=${where}&whereLanguage=lucene`, { waitUntil: 'networkidle' });
    await page.waitForTimeout(2500);
    await page.screenshot({ path: `${DIZIN}/05-arama-sonucu.png` });
    // İlk satıra tıklayıp ayrıntı panelini aç
    const satir = page.locator('table tbody tr').first();
    if (await satir.count()) {
      await satir.click();
      await page.waitForTimeout(2000);
      await page.screenshot({ path: `${DIZIN}/06-log-ayrintisi.png` });
    }
    const bilgi = await page.evaluate(() => document.body.innerText.includes('Merhaba ClickStack'));
    console.log('Arama sonucu sayfada görünüyor mu:', bilgi);
  }
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
