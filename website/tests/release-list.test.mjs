import assert from 'node:assert/strict';
import { test } from 'node:test';
import worker from '../_worker.js';

test('passes the public version page through to Pages static assets', async () => {
  const request = new Request('https://preview.example.org/releases/');
  const page = new Response('<h1>Releases</h1>', { headers: { 'Content-Type': 'text/html' } });
  const env = { ASSETS: { fetch(received) {
    assert.equal(received, request);
    return page;
  } } };
  assert.equal(await worker.fetch(request, env, {}), page);
});

test('release history, latest and download links use the Pages origin', async (t) => {
  const saved = new Map();
  const originalCaches = globalThis.caches;
  globalThis.caches = { default: {
    match: async (key) => saved.get(key)?.clone(),
    put: async (key, response) => saved.set(key, response),
  } };
  t.after(() => {
    if (originalCaches) globalThis.caches = originalCaches;
    else delete globalThis.caches;
  });
  const release = { tag_name: 'v1.1.0', draft: false, body: 'notes', assets: [
    { state: 'uploaded', name: 'app-arm64-v8a-release.apk', size: 30000000 },
    { state: 'starter', name: 'incomplete.ipa' },
  ] };
  const upstreams = [];
  t.mock.method(globalThis, 'fetch', async (url) => {
    upstreams.push(url);
    return url.endsWith('/latest') ? Response.json(release) : Response.json([release], {
      headers: { Link: '<https://api.github.com/repos/Azincc/echo/releases?page=2>; rel="next"' },
    });
  });
  const site = 'https://preview.example.org';
  const request = (path, method = 'GET') =>
    worker.fetch(new Request(site + path, { method }), {}, { waitUntil() {} });
  const list = await request('/api/releases?page=1');
  assert.equal(list.status, 200);
  assert.equal(list.headers.get('Link'), `<${site}/api/releases?page=2>; rel="next"`);
  const [item] = await list.json();
  assert.equal(item.assets.length, 1);
  assert.equal(item.assets[0].browser_download_url, site + '/download/v1.1.0/app-arm64-v8a-release.apk');
  assert.equal(item.html_url, 'https://github.com/Azincc/echo/releases/tag/v1.1.0');
  assert.deepEqual(await (await request('/api/releases/latest')).json(), item);
  assert.equal(await (await request('/api/releases?page=1', 'HEAD')).text(), '');
  assert.equal((await request('/api/releases?page=-1')).status, 400);
  assert.equal((await request('/api/releases/bogus')).status, 404);
  assert.equal((await request('/api/releases', 'POST')).status, 405);
  assert.deepEqual(upstreams, [
    'https://api.github.com/repos/Azincc/echo/releases?per_page=10&page=1',
    'https://api.github.com/repos/Azincc/echo/releases/latest',
  ]);
});

test('serves the shipped page during a GitHub outage and refreshes retained metadata after recovery', async (t) => {
  const saved = new Map();
  const cache = {
    match: async (key) => saved.get(key)?.clone(),
    put: async (key, value) => saved.set(key, value),
  };
  t.mock.method(console, 'warn', () => {});
  t.mock.timers.enable({ apis: ['Date'], now: Date.UTC(2026, 11, 9) });
  globalThis.caches = { default: cache };
  t.after(() => { delete globalThis.caches; });
  const site = 'https://preview.example.org';
  const packaged = { tag_name: 'v1.1.7', assets: [] };
  const updated = { tag_name: 'v1.1.8', assets: [] };
  const env = { ASSETS: { fetch(request) {
    if (new URL(request.url).pathname === '/assets/releases/page-1.json') {
      return Response.json({ items: [packaged], hasNext: true }, { headers: { ETag: '"snapshot-1"' } });
    }
    return new Response(null, { status: 404 });
  } } };
  let rateLimited = true;
  const upstream = t.mock.method(globalThis, 'fetch', async () => rateLimited
    ? new Response(null, { status: 403, headers: { 'X-RateLimit-Remaining': '0' } })
    : Response.json([updated]));
  async function load(page) {
    const pending = [];
    const response = await worker.fetch(new Request(`${site}/api/releases?page=${page}`), env, {
      waitUntil(task) { pending.push(task); },
    });
    await Promise.all(pending);
    return response;
  }

  const first = await load(1);
  assert.equal(first.status, 200);
  assert.equal(first.headers.get('Link'), `<${site}/api/releases?page=2>; rel="next"`);
  assert.equal((await first.json())[0].tag_name, packaged.tag_name);
  assert.equal((await (await load(1)).json())[0].tag_name, packaged.tag_name);
  assert.equal(upstream.mock.callCount(), 1);
  assert.equal((await load(2)).status, 503);

  rateLimited = false;
  t.mock.timers.tick(301000);
  assert.equal((await (await load(1)).json())[0].tag_name, packaged.tag_name);
  assert.equal((await (await load(1)).json())[0].tag_name, updated.tag_name);
});
