#!/usr/bin/env node
// Enrichment crawler for cardart.cc/explore.
// The list API omits origin (non-payment), themes, network and layers.
// Instead of fetching 12,260 detail pages we walk filter partitions of the
// same public explore feed and map card ids -> attribute values.
// Resumable: every page is cached under data/enrich-pages/<partition>/.

import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { unflatten } = require('./vendor/turbo-stream/unflatten.js');

const BASE = 'https://cardart.cc';
const ROOT = path.resolve(import.meta.dirname, '..');
const DATA = path.join(ROOT, 'data');
const PAGES = path.join(DATA, 'enrich-pages');
const UA = 'CardAtlasPersonalArchive/0.1 (one-time personal catalog fetch)';
const CONCURRENCY = 2;
const REQUEST_GAP_MS = 300;

const THEMES = ['anime-cartoon', 'art-culture', 'cute', 'city-travel', 'brands', 'nature', 'sports', 'luxury'];
const NON_PAYMENT = ['transit', 'art', 'car-key', 'emoney', 'id'];
const NETWORKS = ['visa', 'mastercard', 'unionpay', 'amex', 'jcb', 'discover', 'diners', 'maestro', 'bancontact', 'cartes-bancaires', 'docomo-id', 'eftpos', 'elo', 'girocard', 'interac', 'mada', 'mydebit', 'napas', 'quicpay', 'none'];

const PARTITIONS = [
  ...THEMES.map((t) => ({ key: `theme-${t}`, kind: 'theme', value: t, params: { theme: t } })),
  { key: 'layers', kind: 'layers', value: true, params: { layers: 'true' } },
  ...NON_PAYMENT.flatMap((type) => ['real', 'original'].map((o) => ({
    key: `origin-${type}-${o}`, kind: 'origin', value: o, params: { type, origin: o },
  }))),
  ...NETWORKS.map((n) => ({ key: `network-${n}`, kind: 'network', value: n, params: { network: n } })),
];

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function decodeExploreData(text) {
  const line = text.trim().split('\n')[0];
  const data = unflatten.call({ values: [], hydrated: [], deferred: {} }, JSON.parse(line));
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
  const ids = [];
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
        ids: data.page.items.map((it) => it.id),
        nextCursor: data.page.nextCursor,
        fetchedAt: new Date().toISOString(),
      };
      fs.writeFileSync(file, JSON.stringify(page));
    }
    if (total === null) total = page.total;
    ids.push(...page.ids);
    const next = page.nextCursor;
    if (!next || page.ids.length === 0) break;
    if (seenCursors.has(next)) throw new Error(`${p.key}: cursor loop at page ${pageNo}`);
    seenCursors.add(next);
    cursor = next;
  }

  console.log(`[${p.key}] ${ids.length}/${total} ids in ${pageNo} pages`);
  return { key: p.key, kind: p.kind, value: p.value, params: p.params, total, fetched: ids.length, pages: pageNo, ids };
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
        results[i] = { ...PARTITIONS[i], error: String(err), total: null, fetched: 0, pages: 0, ids: [] };
      }
    }
  }
  await Promise.all(Array.from({ length: Math.min(limit, tasks.length) }, worker));
  return results;
}

const started = Date.now();
const results = await runPool(PARTITIONS.map((p) => () => crawlPartition(p)), CONCURRENCY);

const themes = {};
const layers = new Set();
const origins = {};
const networks = {};
for (const r of results) {
  if (r.kind === 'theme') for (const id of r.ids) { (themes[id] ||= []).includes(r.value) || themes[id].push(r.value); }
  else if (r.kind === 'layers') for (const id of r.ids) layers.add(id);
  else if (r.kind === 'origin') for (const id of r.ids) origins[id] = r.value;
  else if (r.kind === 'network') for (const id of r.ids) networks[id] = r.value;
}

const failed = results.filter((r) => r.error).map((r) => ({ key: r.key, error: r.error }));
const report = {
  generatedAt: new Date().toISOString(),
  elapsedSec: Math.round((Date.now() - started) / 1000),
  complete: failed.length === 0,
  failedPartitions: failed,
  partitions: results.map((r) => ({ key: r.key, kind: r.kind, value: r.value, total: r.total, fetched: r.fetched, pages: r.pages, error: r.error || null })),
  counts: { themeCards: Object.keys(themes).length, layers: layers.size, origins: Object.keys(origins).length, networks: Object.keys(networks).length },
};
fs.writeFileSync(path.join(DATA, 'enrichment.json'), JSON.stringify({ ...report, themes, layers: [...layers], origins, networks }));
fs.writeFileSync(path.join(DATA, 'enrichment-report.json'), JSON.stringify(report, null, 2));
console.log(JSON.stringify(report.counts));
console.log('complete:', report.complete, 'failed:', failed.length, 'elapsed:', report.elapsedSec + 's');
if (failed.length) process.exitCode = 2;
