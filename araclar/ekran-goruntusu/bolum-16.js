// Bölüm 16: Chart Explorer'da bir attribute'a göre gruplama ve üretilen SQL.
// TRACE_ADIM=once  → materyalize sütun eklenmeden önce
// TRACE_ADIM=sonra → OdemeYontemi sütunu eklendikten sonra (ekran görüntüsü alınır)
const fs = require('fs');
const { UI, tarayici, girisYap } = require('./ortak');
const DIZIN = '/gorseller/bolum-16';
fs.mkdirSync(DIZIN, { recursive: true });
(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  const sources = await (await page.request.get(UI + '/api/sources')).json();
  const log = sources.find(s => s.kind === 'log');
  const config = {
    source: log.id || log._id, displayType: 'line', granularity: 'auto',
    select: [{ aggFn: 'count', valueExpression: '', aggCondition: '', aggConditionLanguage: 'lucene' }],
    where: process.env.TRACE_WHERE || 'ServiceName:"odeme-api"', whereLanguage: 'lucene',
    groupBy: process.env.TRACE_GRUP || "LogAttributes['odeme.yontemi']",
  };
  const aralik = `&from=${Date.parse('2026-12-20T23:00:00Z')}&to=${Date.parse('2026-12-21T01:15:00Z')}`;
  await page.goto(UI + '/chart?config=' + encodeURIComponent(JSON.stringify(config)) + aralik, { waitUntil: 'networkidle' });
  await page.waitForTimeout(5000);
  await page.screenshot({ path: '/work/k16.png' });
  await page.getByText('Generated SQL').click({ timeout: 5000 }); await page.waitForTimeout(1500);
  console.log((await page.locator('.cm-content').last().innerText()));
  if (process.env.TRACE_ADIM === 'sonra') {
    await page.mouse.wheel(0, 400); await page.waitForTimeout(800);
    await page.screenshot({ path: `${DIZIN}/01-materyalize-sutun-sql.png` });
  }
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
