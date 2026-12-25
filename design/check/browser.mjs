// A small Chromium driver with no dependencies: serves the design folder and speaks the DevTools protocol.
import { spawn } from 'node:child_process';
import { rmSync } from 'node:fs';
import http from 'node:http';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { extname, join, normalize } from 'node:path';

const SITE = new URL('../', import.meta.url).pathname;
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.webp': 'image/webp', '.png': 'image/png', '.woff2': 'font/woff2' };
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// One file of this folder as a web answer.
export async function give(req, res) {
  try {
    let path = normalize(decodeURIComponent(new URL(req.url, 'http://x').pathname)).replace(/^\/+/, ''); if (!path || path.endsWith('/')) path += 'index.html';
    const body = await readFile(join(SITE, path)); res.writeHead(200, { 'content-type': TYPES[extname(path)] ?? 'application/octet-stream' }); res.end(body);
  } catch { res.writeHead(404); res.end(); }
}

export async function start() {
  const server = http.createServer(give);
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const origin = `http://127.0.0.1:${server.address().port}`;
  const profile = await mkdtemp(join(tmpdir(), 'check-'));
  const chrome = spawn(process.env.CHROME ?? 'chromium', ['--headless=new', '--no-sandbox', '--no-proxy-server', '--remote-debugging-port=0', `--user-data-dir=${profile}`, '--no-first-run', 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] });
  process.once('exit', () => { chrome.kill('SIGKILL'); try { rmSync(profile, { recursive: true, force: true, maxRetries: 3 }); } catch { /* still closing */ } }); // also when a check stops half way
  const endpoint = await new Promise((ok, fail) => { let log = ''; chrome.stderr.on('data', (d) => { log += d; const m = log.match(/ws:\/\/\S+/); if (m) ok(m[0]); }); setTimeout(() => fail(new Error(`Chromium did not start: ${log.slice(-300)}`)), 20000).unref(); });
  const pages = await (await fetch(`${endpoint.replace('ws:', 'http:').replace(/\/devtools.*/, '')}/json`)).json();
  const ws = new WebSocket(pages.find((p) => p.type === 'page').webSocketDebuggerUrl); await new Promise((r) => { ws.onopen = r; });
  let id = 0; const waiting = new Map(); const listeners = new Map(); const errors = [];
  ws.onmessage = ({ data }) => { const m = JSON.parse(data); if (m.id) { waiting.get(m.id)?.(m.result ?? m); waiting.delete(m.id); } else { if (m.method === 'Runtime.exceptionThrown') errors.push(m.params.exceptionDetails.exception?.description ?? m.params.exceptionDetails.text); listeners.get(m.method)?.(m.params); } };
  const send = (method, params = {}) => new Promise((r) => { waiting.set(++id, r); ws.send(JSON.stringify({ id, method, params })); });
  const js = async (expression) => (await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true })).result?.value;
  await send('Page.enable'); await send('Runtime.enable');
  return {
    send, js, errors, on: (method, fn) => listeners.set(method, fn),
    async size(width, height, scale = 1, touch = false) { await send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: scale, mobile: touch }); await send('Emulation.setTouchEmulationEnabled', { enabled: touch, maxTouchPoints: 5 }); },
    async open(query) { await send('Page.navigate', { url: 'about:blank' }); await send('Page.navigate', { url: `${origin}/mock/?lab=0&${query}` }); for (let i = 0; i < 600; i++) { await sleep(25); if (await js(`location.search === ${JSON.stringify(`?lab=0&${query}`)} && document.readyState === 'complete' && document.documentElement.dataset.ready === '1'`)) return; } throw new Error(`Page did not open: ${query} ${errors.at(-1) ?? await js('location.href + " " + document.readyState + " " + document.documentElement?.dataset.ready')}`); },
    async picture(full = false) { return Buffer.from((await send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: full })).data, 'base64'); },
    async stop() { ws.close(); server.close(); chrome.kill(); await sleep(200); await rm(profile, { recursive: true, force: true }).catch(() => {}); },
  };
}
