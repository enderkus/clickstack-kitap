// Bölüm 10 ekran görüntüleri: arama ekranı, SQL modu, sütunlar, kayıtlı arama.
const fs = require('fs');
const { UI, tarayici, girisYap } = require('./ortak');
const DIZIN = '/gorseller/bolum-10';
fs.mkdirSync(DIZIN, { recursive: true });

async function demoBitis(page) {
  const r = await page.request.post('http://localhost:8123/', {
    headers: { Authorization: 'Basic ' + Buffer.from('api:api').toString('base64') },
    data: "SELECT toUnixTimestamp64Milli(max(Timestamp)) FROM otel_logs WHERE ServiceName = 'magaza-web'",
  });
  return Number((await r.text()).trim());
}

async function sonucBekle(page) {
  await page.waitForFunction(() => /([\d,]+) results?/i.test(document.body.innerText), null, { timeout: 30000 });
  await page.waitForTimeout(2000);
  const m = (await page.locator('body').innerText()).match(/([\d,]+) results?/i);
  return m[1];
}

(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  const sources = await (await page.request.get(UI + '/api/sources')).json();
  const log = sources.find(s => s.kind === 'log'); const logId = log.id || log._id;
  const T = await demoBitis(page);
  const aralik = `&from=${T - 61 * 60000}&to=${T + 60000}&isLive=false`;
  const git = async (q, dil = 'lucene', ek = '') => {
    await page.goto(`${UI}/search?source=${logId}&where=${encodeURIComponent(q)}&whereLanguage=${dil}${aralik}${ek}`, { waitUntil: 'networkidle' });
    return sonucBekle(page);
  };

  console.log('01', await git('ServiceName:"odeme-api" SeverityText:error'));
  await page.screenshot({ path: `${DIZIN}/01-arama-ekrani.png` });

  console.log('02', await git("ServiceName = 'odeme-api' AND toFloat64OrZero(LogAttributes['odeme.tutar']) > 2000", 'sql'));
  await page.screenshot({ path: `${DIZIN}/02-sql-modu.png` });

  const sutunlar = "Timestamp,ServiceName,SeverityText,LogAttributes['odeme.yontemi'] AS yontem,LogAttributes['odeme.tutar'] AS tutar,Body";
  console.log('03', await git('ServiceName:"odeme-api" SeverityText:error', 'lucene', `&select=${encodeURIComponent(sutunlar)}`));
  await page.screenshot({ path: `${DIZIN}/03-sutunlar.png` });

  await page.getByRole('button', { name: 'Save', exact: true }).click();
  await page.waitForTimeout(1000);
  const dialog = page.getByRole('dialog');
  await dialog.locator('input').first().fill('Ödeme hataları');
  await page.waitForTimeout(500);
  await page.screenshot({ path: `${DIZIN}/04-aramayi-kaydet.png` });
  await dialog.getByRole('button', { name: 'Save' }).click();
  await page.waitForTimeout(2500);
  console.log('url', page.url());
  await page.screenshot({ path: `${DIZIN}/05-kayitli-arama.png` });
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
