'use strict';

const english = document.documentElement.lang === 'en';
const labels = english ? {
  loading: 'Loading releases…', empty: 'No public releases yet.',
  failure: 'Release history is temporarily unavailable. You can still download the stable release above.',
  more: 'Load older releases', retry: 'Try again', notes: 'Release notes',
  original: 'View on GitHub', unsigned: 'unsigned', prerelease: 'Pre-release',
} : {
  loading: '正在加载版本…', empty: '暂无公开版本。',
  failure: '暂时无法读取版本历史。仍可使用上方的稳定版下载链接。',
  more: '加载更早版本', retry: '重试', notes: '更新说明',
  original: '在 GitHub 查看此版本', unsigned: '未签名', prerelease: '预发布',
};
const list = document.getElementById('release-list');
const statusLine = document.getElementById('release-status');
const more = document.getElementById('release-more');
const dateFormat = new Intl.DateTimeFormat(document.documentElement.lang, { dateStyle: 'long' });
let nextPage = 1;
let sourceOrigin = location.origin;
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
  // Static mirrors may not serve the release API or the download proxy.
  for (const origin of new Set([sourceOrigin, officialOrigin])) {
    try {
      const feed = await fetchPage(origin, page);
      sourceOrigin = origin;
      return feed;
    } catch {
      // Try the official API or the copy of this page shipped with the site.
    }
  }
  const { data } = await readJson(new URL('page-' + page + '.json', snapshotDirectory));
  if (!Array.isArray(data?.items) || typeof data.hasNext !== 'boolean') throw new Error('Invalid release snapshot');
  return { items: data.items, hasNext: data.hasNext, downloadOrigin: officialOrigin };
}

function assetLabel(name) {
  const android = name.match(/^app-(arm64-v8a|armeabi-v7a|x86_64)-release\.apk$/i);
  if (android) return 'Android · ' + android[1];
  if (name === 'app-release-unsigned.ipa') return 'iOS · IPA (' + labels.unsigned + ')';
  return name;
}

function releaseRow(release, downloadOrigin) {
  const tag = release.tag_name;
  const row = element('article', '', 'release-row');
  const heading = element('header', '', 'release-heading');
  heading.append(element('h3', release.name || tag));
  const metadata = element('p', '', 'release-meta');
  if (release.name && release.name !== tag) metadata.append(element('span', tag));
  if (release.prerelease) metadata.append(element('span', labels.prerelease));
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
    if (typeof asset?.name !== 'string' || (asset.state && asset.state !== 'uploaded')) continue;
    const path = '/download/' + encodeURIComponent(tag) + '/' + encodeURIComponent(asset.name);
    const link = element('a', assetLabel(asset.name), 'release-package');
    link.href = new URL(path, downloadOrigin).href;
    if (asset.size > 0) link.append(element('small', (asset.size / 1048576).toFixed(1) + ' MiB'));
    packages.append(link);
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
    const { items, hasNext, downloadOrigin } = await getPage(nextPage);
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
