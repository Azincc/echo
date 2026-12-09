import assert from 'node:assert/strict';
import { afterEach, test } from 'node:test';
import worker from '../_worker.js';

const tag = 'v1.1.0';
const asset = 'app-arm64-v8a-release.apk';
const source = 'https://github.com/Azincc/echo/releases/download/' + tag + '/' + asset;
const signed = 'https://release-assets.githubusercontent.com/github-production-release-asset/1/blob?sig=example';
afterEach(() => { delete globalThis.caches; });

function request(t, upstream) {
  const pointers = new Map();
  globalThis.caches = { open: async () => ({
    match: async (key) => pointers.get(key.url)?.clone(),
    put: async (key, response) => { pointers.set(key.url, response); },
  }) };
  t.mock.method(globalThis, 'fetch', upstream);
  return async (options = {}, path = '/download/' + tag + '/' + asset) => {
    const pending = [];
    const incoming = new Request('https://echoesmusic.app' + path, options);
    const result = await worker.fetch(incoming, {}, { waitUntil: (task) => pending.push(task) });
    await Promise.all(pending);
    return result;
  };
}

test('streams only fixed-repository assets and reuses the validated signed location', async (t) => {
  let redirects = 0;
  const download = request(t, async (url, options) => {
    assert.equal(options.redirect, 'manual');
    if (url === source) {
      redirects++;
      assert.equal(options.method, 'HEAD');
      return Response.redirect(signed, 302);
    }
    assert.equal(url, signed);
    assert.equal(options.headers.get('cookie'), null);
    assert.equal(options.headers.get('authorization'), null);
    assert.equal(options.cf.cacheTtlByStatus[200], 3600);
    return new Response(options.method === 'GET' ? 'file' : null, {
      headers: { 'Content-Length': '4', ETag: '"release"', 'Set-Cookie': 'private=ignored' },
    });
  });
  const file = await download({ headers: { Cookie: 'foo=bar', Authorization: 'Bearer test' } });
  assert.equal(file.status, 200);
  assert.equal(file.headers.get('location'), null);
  assert.equal(file.headers.get('set-cookie'), null);
  assert.equal(file.headers.get('content-disposition'), 'attachment; filename="' + asset + '"');
  assert.equal(await file.text(), 'file');
  const head = await download({ method: 'HEAD' });
  assert.equal(head.body, null);
  assert.equal(head.headers.get('content-length'), '4');
  assert.equal(redirects, 1);
});

test('preserves upstream range, unsatisfiable range and ETag responses', async (t) => {
  const download = request(t, async (url, options) => {
    if (url === source) return Response.redirect(signed, 302);
    if (options.headers.has('If-None-Match')) return new Response(null, { status: 304, headers: { ETag: '"v"' } });
    if (options.headers.get('Range') === 'bytes=9-') {
      return new Response(null, { status: 416, headers: { 'Content-Range': 'bytes */4' } });
    }
    assert.equal(options.headers.get('If-Range'), '"v"');
    assert.equal(options.cache, 'no-store');
    return new Response('il', { status: 206, headers: { 'Content-Range': 'bytes 1-2/4', ETag: '"v"' } });
  });
  const partial = await download({ headers: { Range: 'bytes=1-2', 'If-Range': '"v"' } });
  assert.equal(partial.status, 206);
  assert.equal(partial.headers.get('content-range'), 'bytes 1-2/4');
  assert.equal(await partial.text(), 'il');
  const missing = await download({ headers: { Range: 'bytes=9-' } });
  assert.equal(missing.status, 416);
  assert.equal(missing.headers.get('content-range'), 'bytes */4');
  const unchanged = await download({ headers: { 'If-None-Match': '"v"' } });
  assert.equal(unchanged.status, 304);
  assert.equal(unchanged.headers.get('etag'), '"v"');
});

test('rejects unrelated paths, methods and redirect hosts', async (t) => {
  const download = request(t, async (url) => {
    assert.equal(url, source);
    return Response.redirect('https://example.org/asset', 302);
  });
  assert.equal((await download({ method: 'POST' })).status, 405);
  assert.equal((await download({}, '/download/' + tag + '/..%2fexample')).status, 404);
  assert.equal((await download({}, '/download/not-a-version/' + asset)).status, 404);
  assert.equal((await download({}, '/download/' + tag)).status, 404);
  assert.equal((await download()).status, 502);
  assert.equal(globalThis.fetch.mock.callCount(), 1);
});

test('latest download resolves to the versioned same-origin package with a snapshot fallback', async (t) => {
  const origin = 'https://preview.example.org';
  const url = `${origin}/download/latest/${asset}`;
  let upstreamStatus = 302;
  t.mock.method(globalThis, 'fetch', async (target, options) => {
    assert.equal(target, 'https://github.com/Azincc/echo/releases/latest/download/' + asset);
    assert.equal(options.method, 'HEAD');
    return upstreamStatus === 302 ? Response.redirect(source, 302) : new Response(null, { status: upstreamStatus });
  });
  globalThis.caches = { default: { match: async () => undefined, put: async () => {} } };
  const env = { ASSETS: { fetch(snapshotRequest) {
    assert.equal(snapshotRequest.url, origin + '/assets/releases/latest.json');
    return Response.json({ tag_name: 'v1.0.9', assets: [{ name: asset, state: 'uploaded' }] });
  } } };
  const get = () => worker.fetch(new Request(url), env, { waitUntil() {} });
  const latest = await get();
  assert.equal(latest.status, 302);
  assert.equal(latest.headers.get('location'), `${origin}/download/${tag}/${asset}`);
  upstreamStatus = 503;
  assert.equal((await get()).headers.get('location'), `${origin}/download/v1.0.9/${asset}`);
  upstreamStatus = 404;
  assert.equal((await get()).status, 404);
});
