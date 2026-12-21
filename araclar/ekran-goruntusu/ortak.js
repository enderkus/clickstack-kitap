// Ortak yardımcılar: tarayıcı açma, kayıt/giriş, oturumu saklama.
const fs = require('fs');
const { chromium } = require('playwright');

const UI = process.env.UI_URL || 'http://localhost:8080';
const EMAIL = process.env.KITAP_EMAIL || 'admin@example.com';
const SIFRE = process.env.KITAP_SIFRE || 'Kitap-Sifre-2026!';
const OTURUM = process.env.OTURUM_DOSYASI || '/work/.oturum.json';

async function tarayici() {
  const browser = await chromium.launch();
  const ctxOpts = { viewport: { width: 1440, height: 900 }, deviceScaleFactor: 1, locale: 'en-US' };
  if (fs.existsSync(OTURUM)) ctxOpts.storageState = OTURUM;
  const context = await browser.newContext(ctxOpts);
  const page = await context.newPage();
  return { browser, context, page };
}

// Kayıt sayfası açılırsa hesap oluşturur, giriş sayfası açılırsa giriş yapar.
async function girisYap(page, context, { ekranGoruntusu } = {}) {
  await page.goto(UI, { waitUntil: 'networkidle' });
  if (page.url().includes('/register')) {
    if (ekranGoruntusu) await page.screenshot({ path: ekranGoruntusu.kayit });
    await page.fill('input[name=email]', EMAIL);
    await page.fill('input[name=password]', SIFRE);
    await page.fill('input[name=confirmPassword]', SIFRE);
    if (ekranGoruntusu) await page.screenshot({ path: ekranGoruntusu.kayitDolu });
    await page.getByRole('button', { name: 'Create' }).click();
    await page.waitForURL(u => !u.toString().includes('/register'), { timeout: 30000 });
  } else if (page.url().includes('/login')) {
    await page.fill('input[name=email]', EMAIL);
    await page.fill('input[name=password]', SIFRE);
    await page.locator('button[type=submit]').click();
    await page.waitForURL(u => !u.toString().includes('/login'), { timeout: 30000 });
  }
  await page.waitForLoadState('networkidle');
  await context.storageState({ path: OTURUM });
}

async function sayfaBilgisi(page) {
  return page.evaluate(() => {
    const t = el => (el.innerText || el.value || el.getAttribute('aria-label') || el.placeholder || '').trim().replace(/\s+/g, ' ').slice(0, 80);
    return {
      url: location.href,
      title: document.title,
      inputs: [...document.querySelectorAll('input,textarea,select')].map(e => ({ name: e.name, type: e.type, placeholder: e.placeholder })).slice(0, 40),
      buttons: [...new Set([...document.querySelectorAll('button,[role=button],[type=submit]')].map(t).filter(Boolean))].slice(0, 80),
      headings: [...document.querySelectorAll('h1,h2,h3,h4,h5')].map(t).filter(Boolean).slice(0, 40),
      links: [...new Set([...document.querySelectorAll('a')].map(a => t(a) + ' -> ' + a.getAttribute('href')))].slice(0, 80),
    };
  });
}

module.exports = { UI, EMAIL, SIFRE, OTURUM, tarayici, girisYap, sayfaBilgisi };
