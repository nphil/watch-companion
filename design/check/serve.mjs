// Shows the mock-up on one address: node serve.mjs [port]
// It listens on every interface, so Cody's Preview can show it directly on any device and dragging stays smooth.
import http from 'node:http';
import { give } from './browser.mjs';

const port = +(process.argv[2] ?? 8181);
http.createServer((req, res) => {
  res.setHeader('cache-control', 'no-store'); if (/^\/(\?|$)/.test(req.url)) { res.writeHead(302, { location: `/mock/${req.url.slice(1)}` }); res.end(); return; } give(req, res);
}).listen(port, '0.0.0.0', () => console.log(`mock-up on http://127.0.0.1:${port}/mock/`));
