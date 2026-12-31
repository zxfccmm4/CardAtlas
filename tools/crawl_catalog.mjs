#!/usr/bin/env node
// One-time catalog crawler for cardart.cc/explore.
// Walks the public explore feed with cursor pagination (sort=latest),
// partitioned by type/origin so partitions can run in parallel.
// Resumable: every page is cached under data/pages/<partition>/.

import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { unflatten } = require('./vendor/turbo-stream/unflatten.js');

const BASE = 'https://cardart.cc';
const ROOT = path.resolve(import.meta.dirname, '..');
const DATA = path.join(ROOT, 'data');
const PAGES = path.join(DATA, 'pages');
const UA = 'CardAtlasPersonalArchive/0.1 (one-time personal catalog fetch)';
const CONCURRENCY = 2;
const REQUEST_GAP_MS = 350; // gentle pacing: Cloudflare returns 429 when hit too fast

const PARTITIONS = [
  { key: 'payment-real', params: { type: 'payment', origin: 'real' }, expect: 4365 },
  { key: 'payment-original', params: { type: 'payment', origin: 'original' }, expect: 4675 },
  { key: 'transit', params: { type: 'transit' }, expect: 2294 },
  { key: 'art', params: { type: 'art' }, expect: 334 },
  { key: 'car-key', params: { type: 'car-key' }, expect: 278 },
  { key: 'emoney', params: { type: 'emoney' }, expect: 277 },
  { key: 'id', params: { type: 'id' }, expect: 37 },
];

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function decodeExploreData(text) {
  const line = text.trim().split('\n')[0];
  const arr = JSON.parse(line);
  const data = unflatten.call({ values: [], hydrated: [], deferred: {} }, arr);
  const route = data['routes/_site.explore'];
  if (!route || !route.data) throw new Error('unexpected payload shape');
  return route.data;
}

async function fetchPage(params, cursor) {
  const url = new URL('/explore.data', BASE);
  url.searchParams.set('sort', 'latest');
  url.searchParams.set('_routes', 'routes/_site.explore');
  for (const [k, v] of Object.entries(params)) url.searchParams.set(k, v);
  if (cursor) url.searchParams.set('cursor', cursor);

  let lastErr;
  for (let attempt = 1; attempt <= 8; attempt++) {
    try {
      await sleep(REQUEST_GAP_MS);
      const res = await fetch(url, {
        headers: { 'User-Agent': UA, Accept: 'text/x-script, */*' },
        signal: AbortSignal.timeout(30000),
      });
      if (res.status === 429 || res.status === 503) {
        const retryAfter = Number(res.headers.get('retry-after')) || 0;
        const wait = Math.max(retryAfter * 1000, 5000 * attempt);
        console.warn(`  [rate limited] ${res.status}, waiting ${Math.round(wait / 1000)}s (attempt ${attempt})`);
        await sleep(wait);
        continue;
      }
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      return decodeExploreData(await res.text());
    } catch (err) {
      lastErr = err;
      await sleep(1500 * attempt * attempt);
    }
  }
  throw lastErr;
}

async function crawlPartition(p) {
  const dir = path.join(PAGES, p.key);
  fs.mkdirSync(dir, { recursive: true });
  const items = [];
  const seenCursors = new Set();
  let cursor = null;
  let pageNo = 0;
  let total = null;

  for (;;) {
    pageNo += 1;
    const file = path.join(dir, `page-${String(pageNo).padStart(4, '0')}.json`);
    let page;
    if (fs.existsSync(file)) {
      page = JSON.parse(fs.readFileSync(file, 'utf8'));
    } else {
      const data = await fetchPage(p.params, cursor);
      page = {
        cursorIn: cursor,
        total: data.total,
        items: data.page.items,
        nextCursor: data.page.nextCursor,
        fetchedAt: new Date().toISOString(),
      };
      fs.writeFileSync(file, JSON.stringify(page));
    }
    if (total === null) total = page.total;
    items.push(...page.items);
    const next = page.nextCursor;
    if (!next || page.items.length === 0) break;
    if (seenCursors.has(next)) throw new Error(`${p.key}: cursor loop at page ${pageNo}`);
    seenCursors.add(next);
    cursor = next;
  }

  const result = { key: p.key, params: p.params, total, fetched: items.length, pages: pageNo, items };
  fs.writeFileSync(path.join(DATA, `items-${p.key}.json`), JSON.stringify(result));
  console.log(`[${p.key}] done: ${items.length}/${total} items in ${pageNo} pages`);
  return result;
}

async function runPool(tasks, limit) {
  const results = new Array(tasks.length);
  let next = 0;
  async function worker() {
    while (next < tasks.length) {
      const i = next++;
      try {
        results[i] = await tasks[i]();
      } catch (err) {
        console.error(`[${PARTITIONS[i].key}] failed: ${err.message}`);
        results[i] = { key: PARTITIONS[i].key, params: PARTITIONS[i].params, error: String(err), total: null, fetched: 0, pages: 0, items: [] };
      }
    }
  }
  await Promise.all(Array.from({ length: Math.min(limit, tasks.length) }, worker));
  return results;
}

const started = Date.now();
const results = await runPool(PARTITIONS.map((p) => () => crawlPartition(p)), CONCURRENCY);

const byId = new Map();
const dupes = [];
for (const r of results) {
  for (const it of r.items) {
    if (byId.has(it.id)) dupes.push(it.id);
    else byId.set(it.id, it);
  }
}

const items = [...byId.values()];
const failed = results.filter((r) => r.error).map((r) => ({ key: r.key, error: r.error }));
const report = {
  generatedAt: new Date().toISOString(),
  source: `${BASE}/explore`,
  elapsedSec: Math.round((Date.now() - started) / 1000),
  complete: failed.length === 0 && items.length === PARTITIONS.reduce((a, p) => a + p.expect, 0),
  failedPartitions: failed,
  partitions: results.map((r) => ({ key: r.key, params: r.params, total: r.total, fetched: r.fetched, pages: r.pages, error: r.error || null })),
  uniqueCards: items.length,
  duplicateIds: dupes.length,
  expectedSum: PARTITIONS.reduce((a, p) => a + p.expect, 0),
};
fs.writeFileSync(path.join(DATA, 'catalog.json'), JSON.stringify({ ...report, items }));
fs.writeFileSync(path.join(DATA, 'crawl-report.json'), JSON.stringify(report, null, 2));
console.log(JSON.stringify(report, null, 2));
if (failed.length) process.exitCode = 2;
