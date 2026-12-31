#!/usr/bin/env node
// Downloads the w640 WebP of every card into data/images/w640/<id>.webp.
// This is the local copy of "all card art" (and the source for the future offline pack).
// Resumable: existing valid files are skipped. Verifies RIFF/WEBP magic bytes.

import fs from 'node:fs';
import path from 'node:path';

const ROOT = path.resolve(import.meta.dirname, '..');
const DATA = path.join(ROOT, 'data');
const OUT = path.join(DATA, 'images', 'w640');
const REPORT = path.join(DATA, 'download-report.json');
const UA = 'CardAtlasPersonalArchive/0.1 (one-time personal catalog fetch)';
const CONCURRENCY = 6;
const BASE = 'https://cardart.cc';

const catalog = JSON.parse(fs.readFileSync(path.join(ROOT, 'CardAtlas', 'Resources', 'catalog.json'), 'utf8'));
fs.mkdirSync(OUT, { recursive: true });

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function isValidWebp(file) {
  try {
    const fd = fs.openSync(file, 'r');
    const buf = Buffer.alloc(12);
    fs.readSync(fd, buf, 0, 12, 0);
    fs.closeSync(fd);
    return buf.toString('ascii', 0, 4) === 'RIFF' && buf.toString('ascii', 8, 12) === 'WEBP';
  } catch {
    return false;
  }
}

async function download(card) {
  const file = path.join(OUT, `${card.id}.webp`);
  if (isValidWebp(file)) return { id: card.id, status: 'cached', bytes: fs.statSync(file).size };

  const url = `${BASE}/img/cards/${card.id}/${card.iv}/w640.webp`;
  let lastErr = '';
  for (let attempt = 1; attempt <= 5; attempt++) {
    try {
      const res = await fetch(url, {
        headers: { 'User-Agent': UA, Accept: 'image/webp,image/*' },
        signal: AbortSignal.timeout(30000),
      });
      if (res.status === 429 || res.status === 503) {
        const retryAfter = Number(res.headers.get('retry-after')) || 0;
        await sleep(Math.max(retryAfter * 1000, 3000 * attempt));
        lastErr = `HTTP ${res.status}`;
        continue;
      }
      if (!res.ok) { lastErr = `HTTP ${res.status}`; break; }
      const buf = Buffer.from(await res.arrayBuffer());
      if (buf.length < 12 || buf.toString('ascii', 0, 4) !== 'RIFF' || buf.toString('ascii', 8, 12) !== 'WEBP') {
        lastErr = 'not a webp';
        continue;
      }
      fs.writeFileSync(file + '.part', buf);
      fs.renameSync(file + '.part', file);
      return { id: card.id, status: 'downloaded', bytes: buf.length };
    } catch (err) {
      lastErr = String(err.message || err);
      await sleep(500 * attempt * attempt);
    }
  }
  return { id: card.id, status: 'failed', error: lastErr };
}

const started = Date.now();
const cards = catalog.cards;
let next = 0;
let done = 0;
let failed = [];
let downloadedBytes = 0;

async function worker() {
  while (next < cards.length) {
    const i = next++;
    const result = await download(cards[i]);
    done += 1;
    if (result.status === 'failed') failed.push(result);
    else downloadedBytes += result.bytes;
    if (done % 500 === 0) console.log(`progress ${done}/${cards.length} failed=${failed.length}`);
  }
}

await Promise.all(Array.from({ length: CONCURRENCY }, worker));

let fileCount = 0;
let totalBytes = 0;
for (const card of cards) {
  const file = path.join(OUT, `${card.id}.webp`);
  if (fs.existsSync(file)) { fileCount += 1; totalBytes += fs.statSync(file).size; }
}

const report = {
  generatedAt: new Date().toISOString(),
  variant: 'w640',
  elapsedSec: Math.round((Date.now() - started) / 1000),
  expected: cards.length,
  fileCount,
  totalBytes,
  failed: failed.slice(0, 50),
  failedCount: failed.length,
  complete: failed.length === 0 && fileCount === cards.length,
};
fs.writeFileSync(REPORT, JSON.stringify(report, null, 2));
console.log(JSON.stringify({ ...report, failed: undefined }, null, 2));
if (!report.complete) process.exitCode = 2;
