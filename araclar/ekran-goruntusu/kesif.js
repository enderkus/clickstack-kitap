// Oturum açarak bir sayfadaki form alanlarını, düğmeleri ve bağlantıları listeler.
// Kullanım: node kesif.js <yol> [ekran-goruntusu.png]   örn: node kesif.js /search
const { UI, tarayici, girisYap, sayfaBilgisi } = require('./ortak');
(async () => {
  const yol = process.argv[2] || '/';
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  await page.goto(UI + yol, { waitUntil: 'networkidle' });
  await page.waitForTimeout(1500);
  console.log(JSON.stringify(await sayfaBilgisi(page), null, 2));
  await page.screenshot({ path: process.argv[3] || '/work/kesif.png' });
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
