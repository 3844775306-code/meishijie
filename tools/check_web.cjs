'use strict';

// Boot the local single-player build in one isolated headless Edge session.
// The optional --touch run starts in a 2x mobile viewport and uses DOM touch events.
// Optional --shots captures the game tab via CDP. All input uses canvas DOM events.
const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const assert = require('node:assert/strict');
const { once } = require('node:events');
const profileForTest = require('./web_profile.cjs');
const project = fs.realpathSync(path.join(__dirname,'..'));
const override = process.argv.find(arg => arg.startsWith('--dir='));
const base = fs.realpathSync(path.resolve(project, override ? override.slice(6) : 'build/web'));
assert.ok(base.startsWith(project + path.sep),'Web build must be in this project');
const capture = process.argv.includes('--shots');
const rearrange = process.argv.includes('--layout');
if (rearrange) assert.ok(process.argv.includes('--play'),'Use --layout with --play');
const showcase = process.argv.includes('--showcase');
const shots = showcase ? path.join(project,'build','绘卷实机') : path.join(__dirname, '..', 'build', '闯关试玩', '截图');
const localDriver = path.join(__dirname, '..', '.cache', 'py', 'playwright', 'driver', 'package');
const { chromium } = require(fs.existsSync(localDriver) ? localDriver : 'playwright');
const mime = {
  '.json': 'application/json',
  '.js': 'text/javascript', '.html': 'text/html', '.wasm': 'application/wasm',
  '.pck': 'application/octet-stream', '.png': 'image/png',
};

const touch = process.argv.includes('--touch');
if (process.argv.includes('--journey')) assert.ok(touch,'Use --touch --journey for a full touchscreen run');
const viewport = touch ? { width: 844, height: 390 } : { width: 1280, height: 960 };

function serve(req, res) {
  const file = req.url.split('?')[0].slice(1);
  const ext = path.extname(file);
  if (req.method !== 'GET' || !(file==='wok-version.json'||/^index[.a-z0-9-]+$/.test(file)) || !mime[ext]) {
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
    page.on('pageerror', error => { errors.push(error.message); console.error(error.stack || error.message); });
    page.on('console', msg => {
      const line = msg.text();
      logs.push(line);
      if (/SCRIPT ERROR|ERROR:|failed to load resource|WebGL.*(?:INVALID_|CONTEXT_LOST|OUT_OF_MEMORY)/i.test(line) || msg.type() === 'error') errors.push(line);
      if (msg.type() !== 'debug' && (process.argv.includes('--trace') || !/^\[(chef|tap|action|tables|meal)\]/.test(line))) {
        console.log(line.slice(0,480));
      }
    });
    const waitLog = async (pattern, timeout = 45000) => {
      if (!logs.some(s => pattern.test(s))) {
        await page.waitForEvent('console', { predicate: msg => pattern.test(msg.text()), timeout });
      }
    };
    if (process.argv.includes('--observe')) {
      await page.addInitScript(() => {
        const counters = {};
        const proto = WebGL2RenderingContext.prototype;
        for (const key of Object.getOwnPropertyNames(proto)) {
          if (!/^(create|delete|fenceSync)/.test(key) || typeof proto[key] !== 'function') continue;
          const original = proto[key];
          proto[key] = function(...args) {
            counters[key] = (counters[key] || 0)+1;
            if (key==='deleteBuffer' || key==='deleteVertexArray' || key==='deleteSync') {
              counters.highestName = Math.max(counters.highestName||0,args[0]?.name||0);
            }
            return Reflect.apply(original,this,args);
          };
        }
        let frames=0;
        function tick(){frames++; requestAnimationFrame(tick)}
        requestAnimationFrame(tick);
        setInterval(()=>console.log('[resources]', JSON.stringify({frames,heap:performance.memory?.usedJSHeapSize,...counters})),10000);
      });
    }
    const epoch = Date.now();
    const tracing = ['--play','--journey','--pairs'].some(option => process.argv.includes(option));
    await page.goto(url + (tracing ? '#journey-log' : ''), { waitUntil: 'domcontentloaded' });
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
    const cdp = capture ? await context.newCDPSession(page) : null;
    let captureScale = 1;
    const shot = async name => {
      if (!cdp) return;
      fs.mkdirSync(shots, {recursive: true});
      await page.evaluate(async () => {
        for (let i = 0; i < 4; i++) await new Promise(r => requestAnimationFrame(r));
      });
      // CDP reports CSS pixels on some mobile surfaces. Read the live buffer size and capture
      // the matching device pixels from the page compositor, without post-processing the PNG.
      const capturePage = async () => {
        const options = {format:'png',fromSurface:true};
        if (captureScale!==1) options.clip = {x:0,y:0,width:viewport.width,height:viewport.height,scale:captureScale};
        return Buffer.from((await cdp.send('Page.captureScreenshot', options)).data,'base64');
      };
      let png = await capturePage();
      if (png.readUInt32BE(16)!==web.buffer[0] && captureScale===1) {
        captureScale = web.buffer[0]/png.readUInt32BE(16);
        png = await capturePage();
      }
      assert.deepEqual([png.readUInt32BE(16),png.readUInt32BE(20)],web.buffer);
      fs.writeFileSync(path.join(shots,(touch ? '触屏-' : '桌面-')+name+'.png'),png);
    };
    const openTime = Date.now();
    const tap = (x,y) => page.evaluate(async ([useTouch, x, y]) => {
      const canvas = document.querySelector('canvas');
      const bounds = canvas.getBoundingClientRect();
      if (useTouch) {
        const finger = new Touch({ identifier: 3, target: canvas,
          clientX: bounds.left + x, clientY: bounds.top + y });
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
          clientX: bounds.left + x, clientY: bounds.top + y
        }));
      }
    }, [touch,x,y]);
    const uiScale = Math.min(viewport.width/1080, viewport.height/588);
    const w = viewport.width/uiScale, h = viewport.height/uiScale;
    const menuScale = Math.min(w*.43/400,(h-124)/494,1.26);
    const cardX = Math.min(w-428*menuScale,w*.752-200*menuScale);
    const cardY = Math.max(101,(h-472*menuScale)*.54);
    const press = (x,y) => tap(x*uiScale,y*uiScale);
    const settle = async () => page.evaluate(async () => {
      for (let i = 0; i < 4; i++) await new Promise(r => requestAnimationFrame(r));
    });
    await settle();
    await shot('00-主菜单');
    await press(cardX+80*menuScale,cardY+393*menuScale);
    await waitLog(/\[journey\] select stage=1 /, 15000);
    await settle();
    await shot('01-选关');
    await press(w/2+Math.min(w-32,1440)/2-111,h-112);
    await waitLog(/\[journey\] edit stage=1 /, 6000);
    await settle();
    await shot('02-布置厨房');
    if (rearrange) {
      // Save a custom B layout, visit A and return to B before starting.
      const tool = () => press(w-177,42);
      const scale = Math.min((w-16)/1246,(h-204)/680);
      const counter = (dx,dy) => press(w/2+dx*66*scale,h/2-21+(448+dy*58-13-423)*scale);
      await tool(); await settle();
      await counter(-1,0); await settle();
      await counter(-3,-1); await settle();
      await tool(); await settle();
      await tool(); await settle();
    }
    await press(w*0.88,h-46);
    await waitLog(/\[journey\] live stage=1 /, 6000);
    await settle();
    await shot('03-第一篮');
    console.log('KitchenMs', Date.now() - openTime);
    if (process.argv.includes('--pairs')) {
      assert.ok(touch && !process.argv.includes('--journey') && !process.argv.includes('--play'));
      const k = Math.min((w-14)/1246, (h-126)/680);
      await press(w/2-330*k,h/2+13+(448-58-13-423)*k);
      await waitLog(/^\[action\] potato 1 /,10000);
      await page.evaluate(async ([w,h,k]) => {
        const canvas = document.querySelector('canvas');
        const finger = (identifier,x,y) => new Touch({identifier,target:canvas,clientX:k*x,clientY:k*y});
        const left = finger(7,137,h-111), moved = finger(7,168,h-111);
        const right = finger(9,w-237,h-80);
        async function event(type,active,changed) {
          canvas.dispatchEvent(new TouchEvent(type,{view:window,bubbles:true,cancelable:true,
            touches:active,targetTouches:active,changedTouches:[changed]}));
          for (let i=0;i<3;i++) await new Promise(resolve=>requestAnimationFrame(resolve));
        }
        await event('touchstart',[left],left);
        await event('touchstart',[left,right],right);
        await event('touchend',[left],right);
        const action = finger(11,w-115,h-111);
        await event('touchstart',[left,action],action);
        await event('touchend',[left],action);
        await event('touchmove',[moved],moved);
        await event('touchend',[],moved);
      },[w,h,uiScale]);
      await waitLog(/^\[chef\].* potato\/potato /,5000);
      await waitLog(/^\[pad\] steering/,5000);
      console.log('Two fingers OK');
      // Verify the relocated throw pad with actual touch input. From the aisle, aim at the
      // tray immediately east. Retaking the food proves it reached that specific surface.
      const row = h/2+13+(448-13-423)*k;
      await press(w/2-264*k,row);
      const checkpoint = logs.length;
      const now = Number(logs.findLast(line=>line.startsWith('[chef] ')).split(' ')[1]);
      await page.waitForEvent('console',{predicate: msg=>msg.text().startsWith('[chef] ') &&
        Number(msg.text().split(' ')[1])>=now+1.1, timeout:6000});
      await page.evaluate(async ([x,y,delta])=>{
        const canvas=document.querySelector('canvas');
        for (const [type,dx] of [['touchstart',0],['touchmove',delta],['touchend',delta]]){
          const finger=new Touch({identifier:12,target:canvas,clientX:x+dx,clientY:y});
          const active=type==='touchend'?[]:[finger];
          canvas.dispatchEvent(new TouchEvent(type,{view:window,bubbles:true,cancelable:true,
            touches:active,targetTouches:active,changedTouches:[finger]}));
          for(let i=0;i<3;i++)await new Promise(resolve=>requestAnimationFrame(resolve));
        }
      },[(w-68)*uiScale,(h-196)*uiScale,30*uiScale]);
      const thrown = /^\[chef\].* \/potato /;
      if(!logs.slice(checkpoint).some(line=>thrown.test(line))) {
        await page.waitForEvent('console',{predicate:msg=>thrown.test(msg.text()),timeout:5000});
      }
      await press(w/2-198*k,row);
      await waitLog(/^\[action\] s3 1 /,5000);
      await page.waitForEvent('console',{predicate:msg=>/^\[chef\].* potato\/potato /.test(msg.text()),timeout:5000});
      console.log('Throw and retrieve OK');
    }
    if (process.argv.includes('--play') || process.argv.includes('--journey')) {
      // Replay only public inputs with real cooking and walking delays. The trace is produced by
      // tools/campaign_test.tscn -- --trace. No save fixtures or engine calls in the browser.
      const all = process.argv.includes('--journey');
      const runs = JSON.parse(fs.readFileSync(path.join(__dirname, '..', '.cache','journey_taps.json'),'utf8'));
      const sleep = ms => new Promise(resolve => setTimeout(resolve, Math.max(0,ms)));
      const phases = {9:['晨市','午潮','灯市'],10:['双桥','西桥'],12:['东桥','西桥'],
        14:['早市','换岸'],16:['始发','隧道'],17:['开场','站台'],18:['始发','隧道','站台'],
        19:['顺行'],21:['顺行','逆转'],22:['横台'],24:['横台','竖台','对调'],25:['双线'],27:['双线','分拣'],
        28:['冰河','索桥'],29:['冰河','夜雪'],30:['冰河','索桥','夜雪'],31:['上筒','双筒'],32:['双筒','下筒'],
        33:['上筒','双筒','下筒'],34:['下层','升层'],35:['升层','折岛'],36:['下层','升层','折岛']};
      assert.deepEqual(runs.map(r => r.stage),Array.from({length:36},(_,i)=>i+1),'Refresh the trace for all 36 stages');
      for (const {stage,taps} of runs.slice(0,all ? runs.length : 1)) {
        const [wide,tall,cx,cy] = stage<=3 ? [1246,680,800,423] :
          stage<=5 ? [1374,685,800,425.5] : [1570,756,800,426];
        const k = Math.min((w-14)/wide, (h-126)/tall);
        const start = Date.now();
        const name = '第'+stage+'关';
        let count = 0, ready = 0, lastShot = -1, forecast = false, warm = false, trio = false;
        let peak = 0, mealCount = 0;
        const end = new RegExp('live stage='+stage+' .*overlay=(won|lost)');
        async function since(mark, test, what, timeout = 100000) {
          const until = Date.now()+timeout;
          while (Date.now()<until) {
            for (;mark<logs.length;mark++) {
              const line = logs[mark];
              if (line.startsWith('[meal] ')) {
                const [,period,periods,left,guests] = line.split(' ').map(Number);
                peak = Math.max(peak,guests);
                mealCount = Math.max(mealCount,period+1);
                if (capture && all && !forecast && ((stage===1 && period===0) ||
                    (stage===36 && period===periods-2)) && left<=7 && left>2) {
                  forecast = true;
                  await shot(name+(stage===1?'-预警':'-客潮'));
                }
              }
              if (errors.length) throw Error(errors[0]);
              if (test(line)) return line;
              if (end.test(line)) throw Error(name+' '+line+' before '+what);
            }
            await sleep(35);
          }
          throw Error(name+' action '+count+' timed out: '+what);
        }
        // A long run can lose a DOM event while a frame stalls. Only a restart through the
        // visible pause/loss panel is allowed. Never edit saves or skip an action in the trace.
        for (let attempt=1; ; attempt++) {
          try {
            let mark = logs.length;
            let busyShot = false;
            for (const [,dx,dy,key,wave,arrivals,hand,pocket] of taps) {
              // Wait for the same food, receipts, and floor as the reference run.
              // The browser can draw at a very different rate from the fixed-step test.
              if (capture && lastShot===wave-1 && ((stage===18 && wave===2) || ([24,27,36].includes(stage) && wave===1))) {
                await since(mark,line => line.startsWith('[chef] ') && line.includes(' warning '+lastShot+' '),'change warning');
                await shot(name+'-预告');
                if (stage===24) {
                  await since(mark,line => /^\[chef\] [\d.]+ moving 0 /.test(line),'rotating islands');
                  await sleep(820);
                  await shot(name+'-转动');
                }
              }
              await since(mark, line => {
                if (!line.startsWith('[chef] ')) return false;
                const [,now,mode,part,orders,,items] = line.split(' ');
                return mode==='live' && Number(now)>=ready && Number(part)===wave &&
                  Number(orders)>=arrivals && items===hand+'/'+pocket;
              }, 'stage '+stage+' '+wave+' '+key+' need '+hand+'/'+pocket+' at '+ready);
              if (all && wave!==lastShot) {
                if (phases[stage]?.[wave]) await shot(name+'-'+phases[stage][wave]);
                else if ([4,6,8,13,15].includes(stage)) await shot(name+'-开场');
                lastShot = wave;
              }
              if (all && stage===14 && !busyShot && wave===1 && arrivals>=20) {
                await shot(name+'-抢鲜');
                busyShot=true;
              }
              if (capture && stage===27 && !busyShot && wave===1 && arrivals>=39) {
                await shot(name+'-高峰');
                busyShot=true;
              }
              if (capture && !trio && ((stage===33 && arrivals===48) || (stage===36 && arrivals===50))) {
                await shot(name+'-三拼');
                trio = true;
              }
              if (capture && all && stage===1 && !warm && key.startsWith('ticket_')) {
                await shot(name+'-保温');
                warm = true;
              }
              mark = logs.length;
              ready = 0;
              if (key==='swap') {
                if (!touch) throw Error('Run --journey with --touch for hand swapping');
                await press(w-237,h-80);
              } else {
                const relocated = rearrange && key==='s0';
                const [x,y] = relocated ? [-3,-1] : [dx,dy];
                if (key.startsWith('ticket_')) {
                  // Ticket IDs and hit boxes come from the actual drawn board. Use only canvas touch events.
                  const id = Number(key.slice(7));
                  const seat = () => logs.findLast(row => row.startsWith('[tables] '))?.split(' ').slice(1)
                    .map(text=>text.split(',').map(Number)).find(([number])=>number===id);
                  if (!seat()) await since(mark,row=>row.startsWith('[tables] ') && !!seat(),'ticket '+id,5000);
                  const [,px,py] = seat();
                  await press(w*0.5+(px-cx)*k,h*0.5+13+(py-cy)*k);
                } else {
                  await press(w*0.5+(800+x*66-cx)*k,h*0.5+13+(448+y*58-13-cy)*k);
                }
                const action = await since(mark, line => line.startsWith('[action] '), key);
                const [,target,ok,,due] = action.split(' ');
                assert.equal(target,relocated ? 's2' : key,action);
                assert.equal(ok,'1',action);
                ready = Number(due);
                mark = logs.indexOf(action,mark)+1;
                if (all && stage===17 && key==='s0' && hand==='rice_raw' && !busyShot) {
                  await shot(name+'-煮饭');
                  busyShot=true;
                }
                if (capture && stage===25 && key==='pedal') await shot(name+'-换向');
                if (capture && !busyShot && (key==='ring_w' || key==='upper_r' || key==='pipe_ne')) {
                  await sleep(605);
                  await shot(name+'-在途');
                  busyShot=true;
                }
                if (capture && !busyShot && ((stage===20 && key==='s1' && hand==='nuggets') ||
                    (stage===23 && key==='s0' && hand==='chicken_steak_raw') ||
                    (stage===26 && key==='s1' && hand==='patty'))) {
                  await shot(name+'-'+({20:'盖饭',23:'裹粉',26:'组装'})[stage]);
                  busyShot=true;
                }
              }
              count++;
            }
            const outcome = new RegExp('live stage='+stage+' .*overlay=(won|lost)');
            await waitLog(outcome,12000);
            const line = logs.find(s => outcome.test(s));
            console.log('Stage',stage,'actions',count,'meals',mealCount,'peak',peak,'ms',Date.now()-start,line);
            assert.ok(peak<=10,'Too many guests');
            if (all && !line.includes('lost')) assert.equal(mealCount,stage<=8 ? 4 : stage<=18 ? 5 : 6);
            if (capture && line.includes('overlay=won') && [1,9,18,21,24,27,30,33,36].includes(stage)) {
              await sleep(760);
              await shot(name+'-结算');
            }
            assert.ok(line.includes('overlay=won'),line);
            break;
          } catch (failure) {
            console.error(name,'attempt',attempt,'step',count, String(failure),logs.slice(-14));
            if (!all || attempt>=2 || errors.length || logs.some(s=>end.test(s) && s.includes('overlay=won'))) throw failure;
            const lost = logs.some(s=>end.test(s) && s.includes('overlay=lost'));
            if (!lost) {
              await press(w-62,38);
              await waitLog(new RegExp('live stage='+stage+' .*overlay=pause'),5000);
            }
            await settle();
            logs.length = 0;
            await press(w/2+(lost ? 215 : -165),h/2+(lost ? 160 : 132));
            await waitLog(new RegExp('live stage='+stage+' .*overlay=$'),7000);
            await settle();
            count = ready = peak = mealCount = 0;
            lastShot = -1;
            forecast = warm = trio = false;
          }
        }
        if (stage===(all ? runs.length : 1)) break;
        await settle();
        await press(w/2+160,h/2+198);
        await waitLog(new RegExp('edit stage='+(stage+1)+' '),7000);
        await settle();
        if ([4,9,10,14,18,19,21,22,25,27,28,31,34,36].includes(stage+1)) await shot('第'+(stage+1)+'关-布局');
        if (capture && [24,26,29,32,36].includes(stage+1)) {
          await press(w-66,42);
          await waitLog(new RegExp('edit stage='+(stage+1)+' .*overlay=guide'),6500);
          await shot('第'+(stage+1)+'关-菜谱');
          const startClose = logs.length;
          await press(w/2,h/2+202);
          await since(startClose, line => line.includes('edit stage='+(stage+1)+' ') && line.endsWith('overlay='),'close guide',6500);
          await settle();
        }
        if (stage+1===10) {
          // Choose the western island in the real preparation UI. Restore it before replaying.
          const unit = (w-74)/7.26;
          const tile = Math.min((w-16)/1570,(h-204)/756);
          await press(22+unit*.57,h-46);
          await settle();
          await press(w/2-198*tile,h/2-21+(448+58-13-426)*tile);
          await settle();
          await press(28+1.64*unit,h-46);
          await waitLog(/^\[island\] rotate stage=10 turns=0,1 valid=1/,6500);
          await shot('第10关-转向');
          await press(34+2.64*unit,h-46);
          await waitLog(/^\[island\] undo stage=10 turns=1,1 valid=1/,6500);
          await press(22+unit*.57,h-46);
          await settle();
        }
        await press(w*0.88,h-46);
        await waitLog(new RegExp('live stage='+(stage+1)+' '),6000);
        await settle();
      }
    }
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
    if (process.argv.includes('--play')) {
      // IndexedDB must survive a reload in this fresh isolated profile.
      logs.length = 0;
      await page.setViewportSize(viewport);
      await settle();
      await page.reload({waitUntil:'domcontentloaded'});
      await waitLog(/\[boot\] menu dishes=28 recipes=43/);
      await page.waitForFunction(() => !document.getElementById('status'));
      await settle();
      await press(cardX+200*menuScale,cardY+290*menuScale);
      await waitLog(/\[journey\] edit stage=2 /,12000);
      console.log('Progress restored after browser reload.');
    }
    assert.deepEqual(errors, []);
    if (!showcase && capture && ['触屏-第36关-结算','桌面-第1关-结算'].every(file => fs.existsSync(path.join(shots, file+'.png')))) {
      fs.copyFileSync(path.join(__dirname,'campaign_gallery.html'), path.join(shots,'..','index.html'));
    }
    console.log('WEB OK  menu -> levels -> layout -> service -> portrait -> landscape');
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
