'use strict';

const english = document.documentElement.lang === 'en';
const labels = english ? {
  loading: 'Loading releases…', empty: 'No public releases yet.',
  failure: 'Release history is temporarily unavailable. You can still download the stable release above.',
  more: 'Load older releases', retry: 'Try again', notes: 'Release notes',
  original: 'View on GitHub', prerelease: 'Pre-release',
  stable: 'Stable', dev: 'Dev build',
} : {
  loading: '正在加载版本…', empty: '暂无公开版本。',
  failure: '暂时无法读取版本历史。仍可使用上方的稳定版下载链接。',
  more: '加载更早版本', retry: '重试', notes: '更新说明',
  original: '在 GitHub 查看此版本', prerelease: '预发布',
  stable: '稳定版', dev: 'Dev 开发版',
};
const list = document.getElementById('release-list');
const devVersion = document.getElementById('dev-version');
const devPackages = document.getElementById('dev-packages');
// Use the same localized platform names and order for both channels.
const installers = new Map(Array.from(document.querySelectorAll('.stable-packages a'),
  link => [new URL(link.href).pathname.split('/').pop(), link.textContent]));
const statusLine = document.getElementById('release-status');
const more = document.getElementById('release-more');
const dateFormat = new Intl.DateTimeFormat(document.documentElement.lang, { dateStyle: 'long' });
let nextPage = 1;
let sourceOrigin = location.origin;
let usingSnapshot = false;
const officialOrigin = 'https://echoesmusic.app';
const snapshotDirectory = new URL('assets/releases/', document.currentScript.src);
const displayedTags = new Set();

function element(tag, text, className) {
  const node = document.createElement(tag);
  if (text) node.textContent = text;
  if (className) node.className = className;
  return node;
}

async function readJson(url) {
  const abort = new AbortController();
  const timeout = setTimeout(() => abort.abort(), 5000);
  try {
    const response = await fetch(url, { headers: { Accept: 'application/json' }, signal: abort.signal });
    if (!response.ok) throw new Error('Release feed unavailable');
    return { data: await response.json(), headers: response.headers };
  } finally {
    clearTimeout(timeout);
  }
}

async function fetchPage(origin, page) {
  const url = new URL('/api/releases', origin);
  url.searchParams.set('page', page);
  const { data, headers } = await readJson(url);
  if (!Array.isArray(data)) throw new Error('Invalid release feed');
  return { items: data, hasNext: /;\s*rel="next"/i.test(headers.get('Link') || ''), downloadOrigin: origin };
}

async function getPage(page) {
  if (usingSnapshot) return snapshotPage(page);
  const firstSnapshot = page === 1 ? snapshotPage(page).catch(() => null) : null;
  // Static mirrors may not serve the release API or the download proxy.
  for (const origin of new Set([sourceOrigin, officialOrigin])) {
    try {
      const feed = await fetchPage(origin, page);
      // A newly published site can be ahead of the cached API. Keep pagination
      // on the same catalog so the history and Dev download stay in sync.
      const snapshot = await firstSnapshot;
      if (snapshot && newestPublication(snapshot) > newestPublication(feed)) {
        usingSnapshot = true;
        return snapshot;
      }
      sourceOrigin = origin;
      return feed;
    } catch {
      // Try the official API or the copy of this page shipped with the site.
    }
  }
  const snapshot = await (firstSnapshot || snapshotPage(page));
  if (!snapshot) throw new Error('Release feed unavailable');
  usingSnapshot = true;
  return snapshot;
}

function newestPublication({ items }) {
  return Math.max(0, ...items.map(item => Date.parse(item?.published_at) || 0));
}

async function snapshotPage(page) {
  const { data } = await readJson(new URL('page-' + page + '.json', snapshotDirectory));
  if (!Array.isArray(data?.items) || typeof data.hasNext !== 'boolean') throw new Error('Invalid release snapshot');
  return { items: data.items, hasNext: data.hasNext, downloadOrigin: officialOrigin };
}

function channelFor(release) {
  if (typeof release.tag_name !== 'string') return 'prerelease';
  if (release.prerelease === true && /^\d+\.\d+\.\d+-dev\.[1-9]\d{0,3}$/.test(release.tag_name)) return 'dev';
  if (release.prerelease === false && /^v?\d+\.\d+\.\d+$/.test(release.tag_name)) return 'stable';
  return 'prerelease';
}

function uploaded(asset) {
  return typeof asset?.name === 'string' && (!asset.state || asset.state === 'uploaded');
}

function packageLink(downloadOrigin, tag, name, size) {
  const link = element('a', installers.get(name) || name, 'release-package');
  link.href = new URL('/download/' + encodeURIComponent(tag) + '/' + encodeURIComponent(name), downloadOrigin).href;
  if (size > 0) link.append(element('small', (size / 1048576).toFixed(1) + ' MiB'));
  return link;
}

// Parallel CI builds can finish out of order. Compare dev.10 after dev.9.
function showDevPackages({ items, downloadOrigin }) {
  for (const release of items) {
    if (!release || release.draft || !Array.isArray(release.assets) || channelFor(release) !== 'dev') continue;
    const tag = release.tag_name;
    if (tag.localeCompare(devVersion.textContent, 'en', { numeric: true }) <= 0) continue;
    const available = new Set(release.assets.filter(uploaded).map(asset => asset.name));
    const links = [...installers.keys()].filter(name => available.has(name))
      .map(name => packageLink(downloadOrigin, tag, name));
    if (!links.length) continue;
    devVersion.textContent = tag;
    devPackages.replaceChildren(...links);
  }
}

function releaseRow(release, downloadOrigin) {
  const tag = release.tag_name;
  const row = element('article', '', 'release-row');
  const heading = element('header', '', 'release-heading');
  heading.append(element('h3', release.name || tag));
  const metadata = element('p', '', 'release-meta');
  const channel = channelFor(release);
  metadata.append(element('span', labels[channel], 'channel-' + channel));
  if (release.name && !release.name.includes(tag)) metadata.append(element('span', tag));
  const date = new Date(release.published_at);
  if (release.published_at && Number.isFinite(date.getTime())) {
    const time = element('time', dateFormat.format(date));
    time.dateTime = date.toISOString();
    metadata.append(time);
  }
  heading.append(metadata);
  const content = element('div', '', 'release-content');
  const packages = element('div', '', 'release-packages');
  for (const asset of release.assets || []) {
    if (uploaded(asset)) packages.append(packageLink(downloadOrigin, tag, asset.name, asset.size));
  }
  content.append(packages);
  if (release.body?.trim()) {
    const notes = element('details', '', 'release-notes');
    notes.append(element('summary', labels.notes), element('div', release.body, 'release-note-text'));
    content.append(notes);
  }
  const original = element('a', labels.original, 'release-original');
  original.href = 'https://github.com/Azincc/echo/releases/tag/' + encodeURIComponent(tag);
  content.append(original);
  row.append(heading, content);
  return row;
}

async function loadMore() {
  more.disabled = true;
  statusLine.textContent = labels.loading;
  try {
    const feed = await getPage(nextPage);
    const { items, hasNext, downloadOrigin } = feed;
    showDevPackages(feed);
    for (const item of items) {
      if (typeof item?.tag_name !== 'string' || item.draft || displayedTags.has(item.tag_name)) continue;
      list.append(releaseRow(item, downloadOrigin));
      displayedTags.add(item.tag_name);
    }
    statusLine.textContent = list.childElementCount ? '' : labels.empty;
    more.hidden = !hasNext;
    more.textContent = labels.more;
    nextPage++;
  } catch {
    statusLine.textContent = labels.failure;
    more.hidden = false;
    more.textContent = labels.retry;
  } finally {
    more.disabled = false;
  }
}

more.addEventListener('click', loadMore);
loadMore();
