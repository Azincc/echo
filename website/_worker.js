const githubRepo = 'https://github.com/Azincc/echo';
const releasesApi = 'https://api.github.com/repos/Azincc/echo/releases';
const pageSize = 10;

function errorResponse(status, message) {
  return Response.json({ message }, {
    status,
    headers: { 'Cache-Control': 'no-store', 'Access-Control-Allow-Origin': '*' },
  });
}

function publicRelease(release, origin) {
  const tag = encodeURIComponent(release.tag_name);
  return {
    tag_name: release.tag_name,
    name: release.name,
    published_at: release.published_at,
    prerelease: release.prerelease,
    body: release.body,
    html_url: `${githubRepo}/releases/tag/${tag}`,
    assets: release.assets.filter((asset) => asset.state === 'uploaded').map((asset) => ({
      name: asset.name,
      size: asset.size,
      content_type: asset.content_type,
      browser_download_url: `${origin}/download/${tag}/${encodeURIComponent(asset.name)}`,
    })),
  };
}

async function readSnapshot(env, origin, name) {
  if (!env.ASSETS) return null;
  try {
    const file = await env.ASSETS.fetch(new Request(`${origin}/assets/releases/${name}.json`));
    if (file.ok && file.headers.get('Content-Type')?.includes('application/json')) {
      return { data: await file.json(), revision: file.headers.get('ETag') };
    }
    await file.body?.cancel();
  } catch (error) {
    console.warn('Release snapshot unavailable', error.message);
  }
  return null;
}

function metadataResponse(data, latest, hasNext, url, page) {
  const result = latest
    ? publicRelease(data, url.origin)
    : data.filter((release) => !release.draft).map((release) => publicRelease(release, url.origin));
  const headers = {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Expose-Headers': 'Link',
    'Cache-Control': 'public, max-age=60',
    'X-Content-Type-Options': 'nosniff',
  };
  if (hasNext && !latest) headers.Link = `<${url.origin}/api/releases?page=${Number(page) + 1}>; rel="next"`;
  return Response.json(result, { headers });
}

async function fetchMetadata(latest, url, page) {
  try {
    const upstream = await fetch(latest ? `${releasesApi}/latest` : `${releasesApi}?per_page=${pageSize}&page=${page}`, {
      headers: { Accept: 'application/vnd.github+json', 'User-Agent': 'Echoes-Release-Proxy' },
      redirect: 'manual',
      signal: AbortSignal.timeout(4000),
    });
    if (!upstream.ok) {
      console.warn('GitHub release metadata unavailable', upstream.status, upstream.headers.get('X-RateLimit-Remaining'));
      await upstream.body?.cancel();
      return errorResponse(upstream.status === 404 ? 404 : 503, 'Release metadata unavailable');
    }
    const hasNext = /;\s*rel="next"/.test(upstream.headers.get('Link') ?? '');
    return metadataResponse(await upstream.json(), latest, hasNext, url, page);
  } catch (error) {
    console.warn('Release metadata fetch failed', error.message);
    return errorResponse(502, 'Unable to read release metadata');
  }
}

function sendMetadata(response, method) {
  const headers = new Headers(response.headers);
  headers.delete('X-Echoes-Refresh-After');
  headers.delete('X-Echoes-Snapshot-Revision');
  if (response.ok) headers.set('Cache-Control', 'public, max-age=60');
  return new Response(method === 'HEAD' ? null : response.body, { status: response.status, headers });
}

async function releaseMetadata(request, url, env, context) {
  if (!['GET', 'HEAD'].includes(request.method)) {
    return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD' } });
  }
  const path = url.pathname.replace(/\/$/, '');
  const latest = path === '/api/releases/latest';
  if (!latest && path !== '/api/releases') return errorResponse(404, 'Unknown release endpoint');
  const page = url.searchParams.get('page') ?? '1';
  if (!latest && !/^[1-9]\d{0,5}$/.test(page)) return errorResponse(400, 'Invalid page number');

  const listUrl = `${url.origin}/api/releases`;
  const cacheKey = latest ? `${listUrl}/latest` : `${listUrl}?page=${page}`;
  const cache = caches.default;
  const cached = await cache.match(cacheKey);
  if (cached && Number(cached.headers.get('X-Echoes-Refresh-After')) > Date.now()) {
    return sendMetadata(cached, request.method);
  }

  const snapshot = await readSnapshot(env, url.origin, latest ? 'latest' : `page-${page}`);
  let fallback = cached;
  // Prefer a newly deployed snapshot over data retained from an older deployment.
  if (snapshot && (!cached || !snapshot.revision || cached.headers.get('X-Echoes-Snapshot-Revision') !== snapshot.revision)) {
    const { data } = snapshot;
    fallback = metadataResponse(latest ? data : data.items, latest, data.hasNext, url, page);
  }

  async function refresh(retained) {
    const upstream = await fetchMetadata(latest, url, page);
    const response = upstream.ok ? upstream : retained;
    if (!response) return upstream;
    const stored = response.clone();
    const headers = new Headers(stored.headers);
    headers.set('Cache-Control', 'public, max-age=86400');
    headers.set('X-Echoes-Refresh-After', String(Date.now() + (upstream.ok ? 900000 : 300000)));
    if (snapshot?.revision) headers.set('X-Echoes-Snapshot-Revision', snapshot.revision);
    try {
      await cache.put(cacheKey, new Response(stored.body, { headers }));
    } catch (error) {
      console.warn('Unable to cache release metadata', error.message);
    }
    return response;
  }
  if (fallback) {
    context.waitUntil(refresh(fallback.clone()));
    return sendMetadata(fallback, request.method);
  }
  return sendMetadata(await refresh(null), request.method);
}

const releaseBase = githubRepo + '/releases/download/';
const releaseTag = /^v?\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?(?:\+[A-Za-z0-9.-]+)?$/;
const assetName = /^[A-Za-z0-9][A-Za-z0-9._+-]{0,199}$/;
const assetHosts = new Set(['release-assets.githubusercontent.com', 'objects.githubusercontent.com']);
const requestHeaders = ['Range', 'If-Range', 'If-None-Match', 'If-Modified-Since'];
const responseHeaders = ['Content-Length', 'Content-Range', 'ETag', 'Last-Modified', 'Accept-Ranges'];

function failure(status, extraHeaders = {}) {
  return new Response(null, { status, headers: { 'Cache-Control': 'no-store', ...extraHeaders } });
}

async function latestAsset(request, asset, env, context) {
  const origin = new URL(request.url).origin;
  const encoded = encodeURIComponent(asset);
  const key = `${origin}/download/latest/${encoded}`;
  const cache = caches.default;
  const hit = await cache.match(key);
  if (hit) return hit;
  let tag;
  try {
    const github = await fetch(`${githubRepo}/releases/latest/download/${encoded}`, {
      method: 'HEAD', redirect: 'manual', cache: 'no-store', signal: AbortSignal.timeout(4000),
    });
    if (github.status === 404) return failure(404);
    const location = github.headers.get('Location');
    if (github.status >= 300 && github.status < 400 && location?.startsWith(releaseBase)) {
      const [version, filename, extra] = location.slice(releaseBase.length).split('/');
      if (extra === undefined && decodeURIComponent(filename) === asset) tag = decodeURIComponent(version);
    }
  } catch (error) {
    console.warn('Unable to resolve the latest release download', error.message);
  }
  if (!tag || !releaseTag.test(tag)) {
    const snapshot = await readSnapshot(env, origin, 'latest');
    if (!snapshot?.data.assets?.some((file) => file.name === asset && file.state === 'uploaded')) return failure(502);
    tag = snapshot.data.tag_name;
    if (!releaseTag.test(tag)) return failure(502);
  }
  const response = new Response(null, { status: 302, headers: {
    Location: `${origin}/download/${encodeURIComponent(tag)}/${encoded}`,
    'Cache-Control': 'public, max-age=60',
  } });
  context.waitUntil(cache.put(key, response.clone()));
  return response;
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

async function downloadAsset(request, encodedTag, encodedName, env, context) {
  if (request.method !== 'GET' && request.method !== 'HEAD') return failure(405, { Allow: 'GET, HEAD' });
  try {
    const tag = decodeURIComponent(encodedTag);
    const asset = decodeURIComponent(encodedName);
    if (!assetName.test(asset)) return failure(404);
    if (tag === 'latest') return await latestAsset(request, asset, env, context);
    if (tag.length > 100 || !releaseTag.test(tag)) return failure(404);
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

export default {
  fetch(request, env, context) {
    const url = new URL(request.url);
    const path = url.pathname;
    if (path === '/api/releases' || path.startsWith('/api/releases/')) {
      return releaseMetadata(request, url, env, context);
    }
    if (path.startsWith('/download/')) {
      const match = /^\/download\/([^/]+)\/([^/]+)\/?$/.exec(path);
      if (!match) return failure(404);
      return downloadAsset(request, match[1], match[2], env, context);
    }
    return env.ASSETS.fetch(request);
  },
};
