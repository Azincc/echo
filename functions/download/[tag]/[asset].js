const releaseBase = 'https://github.com/Azincc/echo/releases/download/';
const releaseTag = /^v?\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?(?:\+[A-Za-z0-9.-]+)?$/;
const assetName = /^[A-Za-z0-9][A-Za-z0-9._+-]{0,199}$/;
const assetHosts = new Set(['release-assets.githubusercontent.com', 'objects.githubusercontent.com']);
const requestHeaders = ['Range', 'If-Range', 'If-None-Match', 'If-Modified-Since'];
const responseHeaders = ['Content-Length', 'Content-Range', 'ETag', 'Last-Modified', 'Accept-Ranges'];

function failure(status, extraHeaders = {}) {
  return new Response(null, { status, headers: { 'Cache-Control': 'no-store', ...extraHeaders } });
}

async function resolveAsset(context, cache, key, path, cached) {
  // Cache only this small redirect here. The signed URL then doubles as the
  // native fetch cache key, so large packages never need a JS buffer or tee.
  const hit = cached ? await cache.match(key) : null;
  if (hit) return hit;
  const source = await fetch(releaseBase + path, { method: 'HEAD', redirect: 'manual', cache: 'no-store' });
  if (source.status === 404) return failure(404);
  const location = source.headers.get('Location');
  if (![301, 302, 303, 307, 308].includes(source.status) || !location) return failure(502);
  const url = new URL(location);
  if (url.protocol !== 'https:' || !assetHosts.has(url.hostname) || url.port || url.username || url.password) {
    return failure(502);
  }
  const pointer = new Response(null, { headers: { Location: url.href, 'Cache-Control': 'public, max-age=300' } });
  context.waitUntil(cache.put(key, pointer.clone()));
  return pointer;
}

function fetchAsset(url, request) {
  const headers = new Headers({ 'Accept-Encoding': 'identity' });
  for (const name of requestHeaders) {
    if (request.headers.has(name)) headers.set(name, request.headers.get(name));
  }
  // Let the origin evaluate If-Range against the exact representation.
  const caching = headers.has('If-Range') ? { cache: 'no-store' } : {
    cf: { cacheEverything: true, cacheTtlByStatus: { 200: 3600, '201-599': -1 } },
  };
  return fetch(url, { method: request.method, headers, redirect: 'manual', ...caching });
}

export async function onRequest(context) {
  const { request, params } = context;
  if (request.method !== 'GET' && request.method !== 'HEAD') return failure(405, { Allow: 'GET, HEAD' });
  try {
    const tag = decodeURIComponent(params.tag);
    const asset = decodeURIComponent(params.asset);
    if (tag.length > 100 || !releaseTag.test(tag) || !assetName.test(asset)) return failure(404);
    const path = encodeURIComponent(tag) + '/' + encodeURIComponent(asset);
    const cache = await caches.open('echo-release-locations');
    const key = new Request(new URL('/download/' + path, request.url));
    let pointer = await resolveAsset(context, cache, key, path, true);
    if (!pointer.ok) return pointer;
    let file = await fetchAsset(pointer.headers.get('Location'), request);
    if ([401, 403, 410].includes(file.status)) {
      // A signed location can expire before the five-minute cache window.
      await file.body?.cancel();
      pointer = await resolveAsset(context, cache, key, path, false);
      if (!pointer.ok) return pointer;
      file = await fetchAsset(pointer.headers.get('Location'), request);
    }
    if (![200, 206, 304, 416].includes(file.status)) {
      await file.body?.cancel();
      return failure(file.status === 404 ? 404 : 502);
    }
    const headers = new Headers({
      'Access-Control-Allow-Origin': '*',
      'Cache-Control': file.status === 416 ? 'no-store' : 'public, max-age=3600',
      'Content-Disposition': 'attachment; filename="' + asset + '"',
      'Content-Type': 'application/octet-stream',
      'X-Content-Type-Options': 'nosniff',
    });
    for (const name of responseHeaders) {
      if (file.headers.has(name)) headers.set(name, file.headers.get(name));
    }
    return new Response(file.body, { status: file.status, headers });
  } catch (error) {
    return failure(error instanceof URIError ? 404 : 502);
  }
}
