// Verilen sorguları arama ekranında çalıştırır ve "N results" sayısını okur.
// Kullanım: TRACE_DEMO_ZAMAN=<epoch sn> TRACE_SORGULAR=<json dosyası> ./calistir.sh arama-sayac.js
const fs = require('fs');
const { UI, tarayici, girisYap } = require('./ortak');
const T = Number(process.env.TRACE_DEMO_ZAMAN) * 1000;
const sorgular = JSON.parse(fs.readFileSync(process.env.TRACE_SORGULAR, 'utf8'));
(async () => {
  const { browser, context, page } = await tarayici();
  await girisYap(page, context);
  const sources = await (await page.request.get(UI + '/api/sources')).json();
  const kaynak = k => { const s = sources.find(s => s.kind === k); return s.id || s._id; };
  for (const s of sorgular) {
    const url = `${UI}/search?source=${kaynak(s.kaynak)}&where=${encodeURIComponent(s.q)}&whereLanguage=${s.dil || 'lucene'}&from=${T - 62 * 60000}&to=${T + 2 * 60000}&isLive=false`;
    await page.goto(url, { waitUntil: 'networkidle' });
    let sonuc = '?';
    try {
      await page.waitForFunction(() => /([\d,]+) results?|No results/i.test(document.body.innerText), null, { timeout: 20000 });
      await page.waitForTimeout(1500);
      const m = (await page.locator('body').innerText()).match(/([\d,]+) results?/i);
      sonuc = m ? m[1].replace(/,/g, '') : '0';
    } catch (e) {
      const t = await page.locator('body').innerText();
      sonuc = 'HATA: ' + (t.match(/(Error[^\n]{0,150})/) || ['?'])[0];
    }
    console.log(`${s.kaynak}\t${s.dil || 'lucene'}\t${s.q}\t${sonuc}`);
  }
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
