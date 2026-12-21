// Bölüm 19 ekran görüntüsü: saglik.sh'ın gönderdiği nabız log'ları arama ekranında.
const fs = require('fs');
const { UI, tarayici, girisYap } = require('./ortak');
const DIZIN = '/gorseller/bolum-19';
fs.mkdirSync(DIZIN, { recursive: true });

(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  const sources = await (await page.request.get(UI + '/api/sources')).json();
  const log = sources.find(s => s.kind === 'log'); const logId = log.id || log._id;
  const simdi = Date.now();
  const aralik = `&from=${simdi - 30 * 60000}&to=${simdi + 60000}&isLive=false`;
  const q = 'ServiceName:"saglik-kontrolu"';
  await page.goto(`${UI}/search?source=${logId}&where=${encodeURIComponent(q)}&whereLanguage=lucene${aralik}`, { waitUntil: 'networkidle' });
  await page.waitForFunction(() => /([\d,]+) results?/i.test(document.body.innerText), null, { timeout: 30000 });
  await page.waitForTimeout(2000);
  console.log((await page.locator('body').innerText()).match(/([\d,]+) results?/i)[0]);
  await page.screenshot({ path: `${DIZIN}/01-nabiz-loglari.png` });
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
