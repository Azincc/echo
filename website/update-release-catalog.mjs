import { mkdir, readdir, unlink, writeFile } from 'node:fs/promises';

const api = 'https://api.github.com/repos/Azincc/echo/releases';
const directory = new URL('./assets/releases/', import.meta.url);
const headers = { Accept: 'application/vnd.github+json', 'User-Agent': 'Echoes-Website-Catalog' };
if (process.env.GITHUB_TOKEN) headers.Authorization = `Bearer ${process.env.GITHUB_TOKEN}`;

async function get(url) {
  const response = await fetch(url, { headers, signal: AbortSignal.timeout(20000) });
  if (!response.ok) throw new Error(`GitHub returned HTTP ${response.status} for ${url}`);
  return response;
}

// The public catalog contains only fields consumed by the website and app updater.
function publicFields({ tag_name, name, published_at, prerelease, body, assets }) {
  return {
    tag_name, name, published_at, prerelease, body,
    assets: assets.filter(asset => asset.state === 'uploaded')
      .map(({ name, size, content_type, state }) => ({ name, size, content_type, state })),
  };
}

const releases = [];
for (let page = 1; ; page++) {
  const response = await get(`${api}?per_page=100&page=${page}`);
  const items = await response.json();
  releases.push(...items.filter(release => !release.draft).map(publicFields));
  if (!/;\s*rel="next"/.test(response.headers.get('Link') || '')) break;
}
const latest = publicFields(await (await get(`${api}/latest`)).json());

// Fetch the full catalog before changing files so a failed refresh keeps the published data.
const files = new Map([['latest.json', latest]]);
const pageSize = 10;
for (let start = 0; start < releases.length; start += pageSize) {
  files.set(`page-${1 + start / pageSize}.json`, {
    items: releases.slice(start, start + pageSize),
    hasNext: start + pageSize < releases.length,
  });
}
await mkdir(directory, { recursive: true });
for (const [name, data] of files) {
  await writeFile(new URL(name, directory), JSON.stringify(data, null, 2) + '\n');
}
for (const name of await readdir(directory)) {
  if (/^page-[1-9]\d*\.json$/.test(name) && !files.has(name)) await unlink(new URL(name, directory));
}
console.log(`Website catalog: ${releases.length} releases, latest ${latest.tag_name}.`);
