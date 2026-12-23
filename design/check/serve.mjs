// Shows the mock-up, and the page with the choices while that runs, on one address: node serve.mjs [port] [port of the choices]
// It listens on every interface, so Cody's Preview can show it directly on any device and dragging stays smooth.
import http from 'node:http';
import { give } from './browser.mjs';

const [port = 8181, choices = 8178] = process.argv.slice(2).map(Number);
http.createServer((req, res) => {
  res.setHeader('cache-control', 'no-store');
  if (/^\/(mock|icon)\//.test(req.url)) { give(req, res); return; }
  const on = http.request({ host: '127.0.0.1', port: choices, path: req.url, method: req.method, headers: req.headers }, (r) => { res.writeHead(r.statusCode, r.headers); r.pipe(res); });
  on.on('error', () => { if (!res.headersSent) res.writeHead(302, { location: 'mock/' }); res.end(); }); // no choices open: the mock-up itself
  req.pipe(on);
}).listen(port, '0.0.0.0', () => console.log(`mock-up on http://127.0.0.1:${port}/mock/`));
