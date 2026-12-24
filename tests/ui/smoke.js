// UI smoke приложения «Ателье» в headless Chromium.
// Запускать при поднятом демо-стенде: http://127.0.0.1:8082 (API 8084).
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { chromium } = require('playwright-core');

const BASE = process.env.DEMO_WEB || 'http://127.0.0.1:8082';
const API = process.env.DEMO_API || 'http://127.0.0.1:8084';
const CHROME = process.env.CHROMIUM_PATH || [
  '/home/nya/.local/bin/chromium', '/usr/bin/chromium',
  '/usr/bin/chromium-browser', '/usr/bin/google-chrome',
  '/usr/bin/google-chrome-stable',
].find((p) => fs.existsSync(p)) || '/usr/bin/chromium';

function mskText(iso) {
  const d = new Date(new Date(iso).getTime() + 3 * 3600 * 1000);
  const p = (n) => String(n).padStart(2, '0');
  return `${p(d.getUTCDate())}.${p(d.getUTCMonth() + 1)}.${d.getUTCFullYear()} ` +
         `${p(d.getUTCHours())}:${p(d.getUTCMinutes())}`;
}

(async () => {
  let passed = 0;
  const ok = (condition, message) => {
    assert.ok(condition, message);
    passed += 1;
    console.log('PASS  ' + message);
  };

  // Ожидаемое время платежа берём из API, чтобы не зависеть от даты запуска.
  const loginRes = await fetch(API + '/api/v2/auth/login', {
    method: 'POST', headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({login: '+79990000002', password: 'client123'}),
  });
  const login = await loginRes.json();
  const headers = {Authorization: 'Bearer ' + login.token};
  const orders = await (await fetch(API + '/api/v2/orders', {headers})).json();
  const order2 = orders.items.find((o) => o.number === 'АТ-2026-000002');
  const detail = await (await fetch(API + '/api/v2/orders/' + order2.id, {headers})).json();
  const payment = detail.payments[0];
  assert.ok(payment && payment.paid_at, 'в заказе должен быть платёж');
  const expected = mskText(payment.paid_at);

  const browser = await chromium.launch({
    executablePath: CHROME, headless: true,
    args: ['--no-sandbox', '--disable-dev-shm-usage', '--enable-webgl',
           '--use-gl=swiftshader', '--ignore-gpu-blocklist'],
  });
  const context = await browser.newContext({
    viewport: {width: 960, height: 1087}, timezoneId: 'UTC', locale: 'ru-RU',
  });
  const page = await context.newPage();
  await page.goto(BASE + '/', {waitUntil: 'domcontentloaded', timeout: 60000});
  await page.waitForTimeout(6000);
  await page.evaluate(() => {
    const e = document.querySelector('flt-semantics-placeholder');
    if (e) e.click();
  });
  await page.waitForTimeout(1500);

  const catalog = await page.locator('body').innerText();
  ok(catalog.includes('Платье') && catalog.includes('Замена пуговиц'),
     'публичный каталог отображает изделия и услуги');
  ok(await page.evaluate(() => Intl.DateTimeFormat().resolvedOptions().timeZone) === 'UTC',
     'браузер запущен в часовом поясе UTC');

  await page.getByRole('button', {name: 'Войти'}).click();
  await page.waitForTimeout(1200);
  const phone = page.getByRole('textbox', {name: 'Телефон или логин'});
  await phone.click();
  await phone.pressSequentially('+79990000002', {delay: 40});
  assert.equal(await phone.inputValue(), '+79990000002');
  const pass = page.getByRole('textbox', {name: 'Пароль'});
  for (let attempt = 0; attempt < 3; attempt++) {
    await pass.click();
    await page.waitForTimeout(400);
    if (attempt > 0) {
      await pass.press('Control+a');
      await pass.press('Backspace');
    }
    await pass.pressSequentially('client123', {delay: 80});
    if (await pass.inputValue() === 'client123') break;
  }
  assert.equal(await pass.inputValue(), 'client123');
  await page.waitForTimeout(500);
  await page.getByRole('button', {name: 'Войти'}).last().click();
  await page.waitForTimeout(3000);
  const tabs = await page.getByRole('tab').evaluateAll(
    (els) => els.map((e) => e.getAttribute('aria-label')));
  if (!tabs.includes('Заказы')) console.error('UI BODY:', (await page.locator('body').innerText()).slice(0, 500));
  ok(tabs.includes('Заказы') && tabs.includes('Уведомления'),
     'вход клиента: доступны его вкладки');

  await page.getByRole('tab', {name: 'Заказы'}).click();
  await page.waitForTimeout(2000);
  await page.getByRole('button', {name: /АТ-2026-000002/}).click();
  await page.waitForTimeout(2000);
  const body = await page.locator('body').innerText();
  ok(body.includes('АТ-2026-000002') && body.includes('Петрова'),
     'заказ клиента открыт');
  ok(body.includes('24.12.2026') && body.includes(expected),
     `время платежа показано по Москве при UTC-устройстве: ${expected}`);

  console.log(`UI SMOKE: ${passed}/5 проверок пройдено`);
  await browser.close();
})().catch((e) => {
  console.error('FAIL:', e.message);
  process.exit(1);
});
