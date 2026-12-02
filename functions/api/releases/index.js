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

export async function onRequest(context) {
  const { request } = context;
  if (!['GET', 'HEAD'].includes(request.method)) {
    return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD' } });
  }
  const url = new URL(request.url);
  const path = url.pathname.replace(/\/$/, '');
  const latest = path === '/api/releases/latest';
  if (!latest && path !== '/api/releases') return errorResponse(404, 'Unknown release endpoint');
  const page = url.searchParams.get('page') ?? '1';
  if (!latest && !/^[1-9]\d{0,5}$/.test(page)) return errorResponse(400, 'Invalid page number');

  const listUrl = `${url.origin}/api/releases`;
  const cacheKey = latest ? `${listUrl}/latest` : `${listUrl}?page=${page}`;
  const cache = caches.default;
  let response = await cache.match(cacheKey);
  if (!response) {
    try {
      const upstream = await fetch(latest ? `${releasesApi}/latest` : `${releasesApi}?per_page=${pageSize}&page=${page}`, {
        headers: { Accept: 'application/vnd.github+json', 'User-Agent': 'Echoes-Release-Proxy' },
        redirect: 'manual',
      });
      if (!upstream.ok) {
        await upstream.body?.cancel();
        return errorResponse(upstream.status === 404 ? 404 : 503, 'Release metadata unavailable');
      }
      const data = await upstream.json();
      const result = latest
        ? publicRelease(data, url.origin)
        : data.filter((release) => !release.draft).map((release) => publicRelease(release, url.origin));
      const headers = new Headers({
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Expose-Headers': 'Link',
        'Cache-Control': 'public, max-age=60, s-maxage=300',
        'X-Content-Type-Options': 'nosniff',
      });
      if (!latest && /;\s*rel="next"/.test(upstream.headers.get('Link') ?? '')) {
        headers.set('Link', `<${listUrl}?page=${Number(page) + 1}>; rel="next"`);
      }
      response = Response.json(result, { headers });
      context.waitUntil(cache.put(cacheKey, response.clone()));
    } catch (error) {
      console.warn('Release metadata fetch failed', error.message);
      return errorResponse(502, 'Unable to read release metadata');
    }
  }
  return request.method === 'HEAD' ? new Response(null, response) : response;
}
