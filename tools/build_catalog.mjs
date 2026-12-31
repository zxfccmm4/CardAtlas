#!/usr/bin/env node
// Build the compact multi-source catalog bundled with the app from CardArt + Cardentify.
//   inputs : data/catalog.json, data/items-payment-*.json, data/enrichment.json (optional), data/taxonomy.json,
//            optional Cardentify mirror (<CARDENTIFY_DIR>/data/cards.json + data/cardentify/assets-meta.json)
//   outputs: CardAtlas/Resources/catalog.json, data/build-report.json
// Fails with a non-zero exit code if any assertion breaks.

import fs from 'node:fs';
import path from 'node:path';

const ROOT = path.resolve(import.meta.dirname, '..');
const DATA = path.join(ROOT, 'data');
const OUT = path.join(ROOT, 'CardAtlas', 'Resources', 'catalog.json');
const REPORT = path.join(DATA, 'build-report.json');
const CARDENTIFY_DIR = process.env.CARDENTIFY_DIR || '/Users/steve/Downloads/免费区/site_mirror';
const CARDENTIFY_ASSETS_META = path.join(DATA, 'cardentify', 'assets-meta.json');

const base = JSON.parse(fs.readFileSync(path.join(DATA, 'catalog.json'), 'utf8'));
const taxonomyRaw = JSON.parse(fs.readFileSync(path.join(DATA, 'taxonomy.json'), 'utf8'));
const enrichmentPath = path.join(DATA, 'enrichment.json');
const enrichment = fs.existsSync(enrichmentPath) ? JSON.parse(fs.readFileSync(enrichmentPath, 'utf8')) : null;

const errors = [];
const assert = (cond, msg) => { if (!cond) errors.push(msg); };

// payment origin comes from the two base partitions
const paymentOrigin = new Map();
for (const [file, origin] of [['items-payment-real.json', 'real'], ['items-payment-original.json', 'original']]) {
  const p = path.join(DATA, file);
  if (fs.existsSync(p)) {
    for (const it of JSON.parse(fs.readFileSync(p, 'utf8')).items) paymentOrigin.set(it.id, origin);
  }
}

const items = base.items;
assert(Array.isArray(items), 'catalog.items missing');
assert(items.length === 12260, `expected 12260 items, got ${items.length}`);
assert(base.duplicateIds === 0, 'base catalog has duplicate ids');

const HEX = /^#[0-9a-fA-F]{6}$/;
const ID = /^[A-Za-z0-9]+$/;
const validTypes = new Set(taxonomyRaw.types.map((t) => t.slug));
const themeIndex = new Map(taxonomyRaw.themes.map((t, i) => [t.slug, i]));
const networkIndex = new Map(taxonomyRaw.networks.map((n, i) => [n.slug, i]));

// dictionaries
const issuerMap = new Map();
const authors = [];
const authorIndex = new Map();
const authorImage = (a) => (a && typeof a.image === 'string' ? a.image : null);

const cards = [];
const seen = new Set();
for (const it of items) {
  assert(ID.test(it.id), `bad id: ${it.id}`);
  assert(!seen.has(it.id), `duplicate id: ${it.id}`);
  seen.add(it.id);
  assert(validTypes.has(it.typeSlug), `bad type for ${it.id}: ${it.typeSlug}`);

  const m = new RegExp(`^/img/cards/${it.id}/(v\\d+)/w640\\.webp$`).exec(it.images?.w640 || '');
  assert(!!m, `bad image path for ${it.id}: ${it.images?.w640}`);
  const iv = m ? m[1] : 'v1';
  if (it.cleanTile) {
    const cm = new RegExp(`^/img/cards/${it.id}/(v\\d+)/clean-w640\\.webp$`).exec(it.cleanTile.w640 || '');
    assert(!!cm && cm[1] === iv, `clean image version mismatch for ${it.id}`);
  }

  if (it.issuer?.slug) {
    if (!issuerMap.has(it.issuer.slug)) {
      const { slug, zh = null, en = null, ja = null, ko = null, zht = null } = it.issuer;
      issuerMap.set(slug, { slug, zh, en, ja, ko, zht });
    }
  }

  let a = -1;
  if (it.author?.id) {
    if (!authorIndex.has(it.author.id)) {
      authorIndex.set(it.author.id, authors.length);
      authors.push({ id: it.author.id, name: it.author.name || it.author.handle || '', handle: it.author.handle || '', image: authorImage(it.author) });
    }
    a = authorIndex.get(it.author.id);
  }

  const origin = paymentOrigin.get(it.id) || enrichment?.origins?.[it.id] || null;
  const themes = (enrichment?.themes?.[it.id] || []).map((t) => themeIndex.get(t)).filter((i) => i !== undefined).sort((x, y) => x - y);
  const networkSlug = enrichment?.networks?.[it.id] || null;
  if (networkSlug) assert(networkIndex.has(networkSlug), `bad network for ${it.id}: ${networkSlug}`);

  // compact card: null/zero/empty fields are omitted to keep the bundled JSON small
  const card = { id: it.id, t: it.title ?? '', ty: it.typeSlug };
  if (it.titleEn) card.te = it.titleEn;
  if (it.issuer?.slug) card.is = it.issuer.slug;
  if (it.issuerName) card.in = it.issuerName;
  if (it.issuer?.slug && !it.issuerInTitle) card.pre = 1;
  if (it.regionCode) card.rg = it.regionCode;
  if (origin) card.og = origin === 'real' ? 0 : 1;
  if (themes.length) card.th = themes;
  if (networkSlug) card.nw = networkIndex.get(networkSlug);
  if (a >= 0) card.a = a;
  if (HEX.test(it.dominantColor || '')) card.dc = it.dominantColor.toUpperCase();
  if (it.likeCount) card.lk = it.likeCount | 0;
  if (it.downloadCount) card.dl = it.downloadCount | 0;
  if (it.commentCount) card.cm = it.commentCount | 0;
  if (it.featured) card.ft = 1;
  if (it.cleanTile) card.cl = 1;
  if (enrichment?.layers?.includes(it.id)) card.ly = 1;
  card.iv = iv;
  card.pub = Math.floor((it.publishedAt || 0) / 1000);
  cards.push(card);
}

assert(seen.size === 12260, `unique id count ${seen.size} != 12260`);

const taxonomy = {
  types: taxonomyRaw.types.map(({ slug, zh, en, ja, ko, zht, icon }) => ({ slug, zh, en, ja, ko, zht, icon })),
  themes: taxonomyRaw.themes,
  regions: taxonomyRaw.regions,
  networks: [...taxonomyRaw.networks],
};

// Ensure MIR network exists for Cardentify cards.
if (!taxonomy.networks.some((n) => n.slug === 'mir')) {
  taxonomy.networks.push({ slug: 'mir', zh: 'MIR（俄罗斯）', en: 'MIR', ja: 'MIR（ロシア）', ko: 'MIR (러시아)', zht: 'MIR（俄羅斯）' });
}
const mergedNetworkIndex = new Map(taxonomy.networks.map((n, i) => [n.slug, i]));
const validRegions = new Set(taxonomy.regions.map((r) => r.code));

// Merge Cardentify mirror when present.
let cardentifyCount = 0;
let cardentifyGeneratedAt = null;
const cardentifyCardsPath = path.join(CARDENTIFY_DIR, 'data', 'cards.json');
const cardentifyManifestPath = path.join(CARDENTIFY_DIR, 'data', 'manifest.json');
if (fs.existsSync(cardentifyCardsPath)) {
  assert(fs.existsSync(CARDENTIFY_ASSETS_META), `missing ${CARDENTIFY_ASSETS_META}`);
  const ceCards = JSON.parse(fs.readFileSync(cardentifyCardsPath, 'utf8'));
  const ceAssets = fs.existsSync(CARDENTIFY_ASSETS_META)
    ? JSON.parse(fs.readFileSync(CARDENTIFY_ASSETS_META, 'utf8'))
    : {};
  if (fs.existsSync(cardentifyManifestPath)) {
    cardentifyGeneratedAt = JSON.parse(fs.readFileSync(cardentifyManifestPath, 'utf8')).generated_at || null;
  }

  const norm = (s) => (s || '').toLowerCase().trim().replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
  const issuerByNorm = new Map();
  for (const iss of issuerMap.values()) {
    for (const v of [iss.slug, iss.zh, iss.en, iss.zht, iss.ja, iss.ko]) {
      if (v) issuerByNorm.set(norm(v), iss.slug);
    }
  }
  const issuerAliases = new Map([
    [norm('香港上海滙豐銀行'), 'hsbc-hk'],
    [norm('The Hongkong and Shanghai Banking Corporation'), 'hsbc-hk'],
    [norm('HSBC Bank (Australia)'), 'hsbc-au'],
    [norm('HSBC Bank (United Kingdom)'), 'hsbc-uk'],
    [norm('HSBC Bank (USA)'), 'hsbc-us'],
    [norm('Commonwealth Bank of Australia'), 'commbank'],
    [norm('Australia and New Zealand Banking Group'), 'anz'],
    [norm('Citibank'), 'citi'],
    [norm('Monzo Bank'), 'monzo'],
    [norm('Royal Bank of Canada'), 'rbc'],
    [norm('The Toronto-Dominion Bank'), 'td'],
    [norm('United Overseas Bank'), 'uob'],
    [norm('JCBクレジットカード'), 'jcb'],
    [norm('JCB International Credit Card'), 'jcb'],
    [norm('トヨタファイナンス'), 'toyota-finance'],
    [norm('Toyota Finance Corporation'), 'toyota-finance'],
  ]);
  const brandToNetwork = {
    VISA: 'visa',
    Mastercard: 'mastercard',
    UnionPay: 'unionpay',
    AMEX: 'amex',
    JCB: 'jcb',
    MIR: 'mir',
  };
  const slugify = (s) => (s || '')
    .toLowerCase()
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');

  const resolveIssuerSlug = (iss) => {
    if (!iss || (!iss.name && !iss.english_name)) return null;
    for (const candidate of [iss.name, iss.english_name]) {
      const k = norm(candidate);
      if (!k) continue;
      if (issuerAliases.has(k) && issuerMap.has(issuerAliases.get(k))) return issuerAliases.get(k);
      if (issuerByNorm.has(k)) return issuerByNorm.get(k);
    }
    const baseSlug = slugify(iss.english_name || iss.name) || 'issuer';
    let slug = `ce-${baseSlug}`.slice(0, 48);
    let n = 2;
    while (issuerMap.has(slug)) {
      const existing = issuerMap.get(slug);
      if (existing.zh === (iss.name || null) && existing.en === (iss.english_name || null)) return slug;
      slug = `ce-${baseSlug.slice(0, 40)}-${n++}`;
    }
    issuerMap.set(slug, {
      slug,
      zh: iss.name || null,
      en: iss.english_name || null,
      ja: null,
      ko: null,
      zht: null,
    });
    for (const v of [iss.name, iss.english_name]) {
      if (v) issuerByNorm.set(norm(v), slug);
    }
    return slug;
  };

  for (const it of ceCards) {
    const id = `ce-${it.id}`;
    assert(!seen.has(id), `duplicate cardentify id: ${id}`);
    seen.add(id);

    const rawImgs = Array.isArray(it.images) ? it.images : [];
    assert(rawImgs.length > 0, `cardentify ${id} has no images`);
    // Prefer the first high-quality raster image as primary cover.
    const ranked = rawImgs.map((im, idx) => ({
      im,
      idx,
      score: (im.low_quality ? 2 : 0) + ((im.local || '').toLowerCase().endsWith('.svg') ? 1 : 0),
    })).sort((a, b) => a.score - b.score || a.idx - b.idx);
    const primary = ranked[0].im;
    const extras = ranked.slice(1).map((x) => x.im);

    const getAsset = (im) => {
      const aid = String(im.asset_id);
      const m = ceAssets[aid];
      assert(!!m, `missing assets-meta for cardentify ${id} asset ${aid}`);
      return { aid, meta: m };
    };
    const primaryAsset = getAsset(primary);
    const issuerSlug = resolveIssuerSlug(it.issuer);
    const regionCode = it.card?.country || it.issuer?.country || null;
    if (regionCode) assert(validRegions.has(regionCode), `unknown region ${regionCode} for ${id}`);
    const nwSlug = it.card?.brand ? brandToNetwork[it.card.brand] : null;
    if (it.card?.brand) assert(!!nwSlug && mergedNetworkIndex.has(nwSlug), `unknown brand ${it.card.brand} for ${id}`);

    const card = {
      id,
      src: 'cardentify',
      t: (it.name || '').trim(),
      ty: 'payment',
      og: 0,
      iv: 'v1',
      aid: primaryAsset.aid,
      im: primary.local,
    };
    if (issuerSlug) card.is = issuerSlug;
    if (it.issuer?.name || it.issuer?.english_name) card.in = it.issuer.name || it.issuer.english_name;
    if (regionCode) card.rg = regionCode;
    if (nwSlug) card.nw = mergedNetworkIndex.get(nwSlug);
    if (primaryAsset.meta?.dc && HEX.test(primaryAsset.meta.dc)) card.dc = primaryAsset.meta.dc;
    if (primaryAsset.meta?.w) card.w = primaryAsset.meta.w;
    if (primaryAsset.meta?.h) card.h = primaryAsset.meta.h;
    if (primaryAsset.meta?.svgPng) card.sp = primaryAsset.meta.svgPng;
    if (Array.isArray(it.bins) && it.bins.length) card.bins = it.bins.map(String).filter(Boolean);
    if (it.card?.type) card.ct = it.card.type;
    if (it.card?.level && String(it.card.level).trim()) card.lv = String(it.card.level).trim();
    if (it.card?.discontinued) card.dis = 1;
    if (primary.source) card.isrc = primary.source;
    if (primary.low_quality) card.lq = 1;
    if (it.manager?.name || it.manager?.english_name) card.mg = it.manager.name || it.manager.english_name;

    if (extras.length) {
      card.ai = extras.map((ex) => {
        const ea = getAsset(ex);
        const obj = { aid: ea.aid, im: ex.local };
        if (ea.meta?.svgPng) obj.sp = ea.meta.svgPng;
        if (ea.meta?.w) obj.w = ea.meta.w;
        if (ea.meta?.h) obj.h = ea.meta.h;
        if (ex.source) obj.src = ex.source;
        if (ex.low_quality) obj.lq = 1;
        return obj;
      });
    }

    cards.push(card);
    cardentifyCount += 1;
  }
}

const timestamps = [base.generatedAt, cardentifyGeneratedAt].filter(Boolean).map((s) => Date.parse(s)).filter((n) => !Number.isNaN(n));
const generatedAt = timestamps.length ? new Date(Math.max(...timestamps)).toISOString() : new Date().toISOString();

const out = {
  schemaVersion: 2,
  generatedAt,
  source: 'https://cardart.cc/explore',
  sources: cardentifyCount > 0 ? ['cardart', 'cardentify'] : ['cardart'],
  count: cards.length,
  taxonomy,
  issuers: [...issuerMap.values()].sort((a, b) => a.slug.localeCompare(b.slug)),
  authors,
  cards,
};

fs.mkdirSync(path.dirname(OUT), { recursive: true });
const json = JSON.stringify(out);
fs.writeFileSync(OUT, json);

const cardartCards = cards.filter((c) => !c.src || c.src === 'cardart');
const cardentifyOutCards = cards.filter((c) => c.src === 'cardentify');
const coverage = {
  cardart: cardartCards.length,
  cardentify: cardentifyOutCards.length,
  origin: cards.filter((c) => c.og !== undefined).length,
  themes: cards.filter((c) => c.th && c.th.length > 0).length,
  network: cards.filter((c) => c.nw !== undefined).length,
  layers: cards.filter((c) => c.ly).length,
  clean: cards.filter((c) => c.cl).length,
  featured: cards.filter((c) => c.ft).length,
  validDominantColor: cards.filter((c) => c.dc).length,
  noRegion: cards.filter((c) => !c.rg).length,
  noIssuer: cards.filter((c) => !c.is).length,
  issuerNameOnly: cards.filter((c) => !c.is && c.in).length,
  cardentifyWithBins: cardentifyOutCards.filter((c) => c.bins && c.bins.length).length,
  cardentifyMultiImage: cardentifyOutCards.filter((c) => c.ai && c.ai.length).length,
  cardentifySvgConverted: cardentifyOutCards.filter((c) => c.sp).length,
  sameTitleGroups: (() => { const g = new Map(); for (const c of cards) { const k = c.t.trim(); g.set(k, (g.get(k) || 0) + 1); } return [...g.values()].filter((n) => n > 1).length; })(),
};

const report = {
  generatedAt: new Date().toISOString(),
  schemaVersion: out.schemaVersion,
  enrichmentApplied: !!enrichment,
  count: cards.length,
  issuers: out.issuers.length,
  authors: authors.length,
  sizeBytes: Buffer.byteLength(json),
  coverage,
  errors,
};
fs.writeFileSync(REPORT, JSON.stringify(report, null, 2));
console.log(JSON.stringify(report, null, 2));
if (errors.length) { console.error('ASSERTIONS FAILED'); process.exit(1); }
if (Buffer.byteLength(json) > 4.5 * 1024 * 1024) { console.error('catalog exceeds 4.5 MB'); process.exit(1); }
