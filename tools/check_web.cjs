'use strict';

// Boot the local single-player build in one isolated headless Edge session.
// The optional --touch run starts in a 2x mobile viewport and uses DOM touch events.
// No screenshots, synthetic OS input or calls into the game's internals.
const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const assert = require('node:assert/strict');
const { once } = require('node:events');
const profileForTest = require('./web_profile.cjs');
const base = path.join(__dirname, '..', 'build', 'street-visual', 'web');
const localDriver = path.join(__dirname, '..', '.cache', 'py', 'playwright', 'driver', 'package');
const { chromium } = require(fs.existsSync(localDriver) ? localDriver : 'playwright');
const mime = {
  '.js': 'text/javascript', '.html': 'text/html', '.wasm': 'application/wasm',
  '.pck': 'application/octet-stream', '.png': 'image/png',
};

const touch = process.argv.includes('--touch');
const viewport = touch ? { width: 844, height: 390 } : { width: 1280, height: 960 };

function serve(req, res) {
  const file = req.url.split('?')[0].slice(1);
  const ext = path.extname(file);
  if (req.method !== 'GET' || !/^index[.a-z0-9-]+$/.test(file) || !mime[ext]) {
    res.writeHead(404).end();
    return;
  }
  const asset = path.join(base, file);
  if (!fs.existsSync(asset) || fs.lstatSync(asset).isSymbolicLink()) {
    res.writeHead(404).end();
    return;
  }
  res.writeHead(200, { 'Content-Type': mime[ext], 'Content-Length': fs.statSync(asset).size });
  fs.createReadStream(asset).on('error', () => res.destroy()).pipe(res);
}

async function run() {
  for (const asset of ['index.html', 'index.pck', 'index.js', 'index.wasm']) {
    assert.ok(fs.statSync(path.join(base, asset)).size);
  }
  const trial = profileForTest();
  const server = http.createServer(serve);
  let context;
  try {
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const url = 'http://127.0.0.1:' + server.address().port + '/index.html';
    const artifacts = path.join(trial.run, 'artifacts');
    fs.mkdirSync(artifacts);
    context = await chromium.launchPersistentContext(path.join(trial.run, 'profile'), {
      headless: true, channel: 'msedge', viewport,
      hasTouch: touch, isMobile: touch, deviceScaleFactor: touch ? 2 : 1,
      artifactsDir: artifacts, downloadsPath: artifacts, acceptDownloads: false,
      args: ['--enable-gpu', '--use-angle=d3d11', '--ignore-gpu-blocklist', '--mute-audio',
        '--no-first-run', '--disable-sync', '--disable-background-networking',
        '--disable-crash-reporter', '--disable-breakpad']
    });
    const page = context.pages()[0] || await context.newPage();
    const logs = [], errors = [];
    await context.route('**/*', route => {
      const link = new URL(route.request().url());
      return link.origin === new URL(url).origin ? route.continue() : route.abort();
    });
    page.on('pageerror', error => { errors.push(error.message); console.error(error.message); });
    page.on('console', msg => {
      const line = msg.text();
      logs.push(line);
      if (/SCRIPT ERROR|ERROR:|failed to load resource|WebGL.*(?:INVALID_|CONTEXT_LOST|OUT_OF_MEMORY)/i.test(line) || msg.type() === 'error') errors.push(line);
      if (msg.type() !== 'debug') console.log(line.slice(0, 480));
    });
    const waitLog = async (pattern, timeout = 45000) => {
      if (!logs.some(s => pattern.test(s))) {
        await page.waitForEvent('console', { predicate: msg => pattern.test(msg.text()), timeout });
      }
    };
    const epoch = Date.now();
    await page.goto(url, { waitUntil: 'domcontentloaded' });
    await waitLog(/\[boot\] menu dishes=28 recipes=43/);
    await page.waitForFunction(() => !document.getElementById('status'));
    const web = await page.evaluate(() => {
      const canvas = document.querySelector('canvas');
      const gl = canvas.getContext('webgl2');
      if (!gl || gl.isContextLost()) throw new Error('No live WebGL 2 context');
      const ext = gl.getExtension('WEBGL_debug_renderer_info');
      const renderer = gl.getParameter(ext ? ext.UNMASKED_RENDERER_WEBGL : gl.RENDERER);
      return { renderer, width: canvas.clientWidth, height: canvas.clientHeight,
        buffer: [canvas.width, canvas.height], dpr: devicePixelRatio, touches: navigator.maxTouchPoints };
    });
    const menuTime = Date.now() - epoch;
    console.log('WebGL', web, 'menuMs', menuTime);
    assert.doesNotMatch(web.renderer, /swiftshader|software rasterizer/i);
    assert.equal(web.width, viewport.width);
    assert.equal(web.height, viewport.height);
    if (touch) assert.ok(web.touches > 0 && web.dpr === 2);
    const scale = web.buffer[0] / viewport.width;
    assert.ok(scale === 1 || scale === web.dpr);
    assert.equal(web.buffer[1], viewport.height * scale);
    // Hit the middle of the current opening button, away from the row below it.
    const openTime = Date.now();
    await page.evaluate(async useTouch => {
      const canvas = document.querySelector('canvas');
      const bounds = canvas.getBoundingClientRect();
      if (useTouch) {
        const finger = new Touch({ identifier: 3, target: canvas,
          clientX: bounds.left + 639, clientY: bounds.top + 129 });
        for (const type of ['touchstart', 'touchend']) {
          await new Promise(resolve => requestAnimationFrame(resolve));
          const active = type === 'touchstart' ? [finger] : [];
          canvas.dispatchEvent(new TouchEvent(type, {
            view: window, bubbles: true, cancelable: true, touches: active,
            targetTouches: active, changedTouches: [finger]
          }));
        }
        return;
      }
      for (const type of ['mousemove', 'mousedown', 'mouseup']) {
        await new Promise(resolve => requestAnimationFrame(resolve));
        canvas.dispatchEvent(new MouseEvent(type, {
          view: window, bubbles: true, cancelable: true, button: 0, buttons: type === 'mousedown' ? 1 : 0,
          clientX: bounds.left + 989 * bounds.width / 1280, clientY: bounds.top + 368 * bounds.height / 960
        }));
      }
    }, touch);
    await waitLog(/\[boot\] kitchen day=1 menu=1 running=true/i, 25000);
    console.log('KitchenMs', Date.now() - openTime);
    const resize = async (width, height) => {
      await page.setViewportSize({ width, height });
      await page.waitForFunction(([w, h, k]) => {
        const c = document.querySelector('canvas');
        return c.clientWidth === w && c.clientHeight === h && c.width === w * k && c.height === h * k;
      }, [width, height, scale], { timeout: 10000 });
      const fields = await page.evaluate(async () => {
        for (let i = 0; i < 6; i++) await new Promise(resolve => requestAnimationFrame(resolve));
        const canvas = document.querySelector('canvas');
        const tip = document.getElementById('rotate-tip');
        const gl = canvas.getContext('webgl2');
        const expected = WebGL2RenderingContext.prototype.getParameter.call(gl, gl.SCISSOR_TEST);
        if (gl.getParameter(gl.SCISSOR_TEST) !== expected) throw new Error('Scissor state mismatch');
        return [canvas.width, canvas.height, !gl.isContextLost(),
          !!(tip && tip.offsetHeight), document.querySelector('meta[name=viewport]').content.includes('viewport-fit=cover')];
      });
      console.log('canvas, live, portrait prompt, insets', fields);
      assert.deepEqual(fields, [width * scale, height * scale, true, height > width, true]);
    };
    await resize(1366, 768);
    await resize(844, 390);
    await resize(667, 375);
    await resize(390, 844);
    const dismissed = await page.evaluate(() => {
      const button = document.querySelector('#rotate-tip button');
      button.dispatchEvent(new MouseEvent('click', { view: window, bubbles: true, cancelable: true }));
      return !button.offsetHeight && sessionStorage.getItem('mtj-rotate-ok') === '1';
    });
    assert.equal(dismissed, true);
    await resize(1024, 768);
    assert.deepEqual(errors, []);
    console.log('WEB OK  main menu -> day 1 -> rotation -> continue portrait -> landscape');
  } finally {
    try {
      if (context) await context.close();
    } finally {
      server.close();
      server.closeAllConnections();
      trial.retire();
    }
  }
}

run().catch(error => { console.error(error); process.exitCode = 1; });
