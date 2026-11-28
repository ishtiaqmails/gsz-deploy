#!/usr/bin/env bash
# stepZayronLibraryExact — make zayron.tv IPTV cards show galaxyzayron's EXACT raw-preferred counts.
#  1) lib/gszLibrary.js: pull raw_live/raw_vod/raw_series and return raw-preferred (mirrors galaxyzayron).
#  2) lib/data.js: format the synced counts EXACTLY (toLocaleString) instead of niceNum rounding — both sync blocks.
#  Backup + overwrite(gszLibrary) + anchored patch(data.js, aborts if line absent) + node --check + pm2 restart zayron
#  + health 200 + auto-revert. Only two zayron lib files change; galaxyzayron + the bot are untouched.
set -e
Z=/opt/zayron; cd "$Z"
ZPORT=$(grep -E '^PORT=' .env 2>/dev/null | head -1 | cut -d= -f2 | tr -d ' "'\''' ); ZPORT=${ZPORT:-3500}
TS=$(date +%s); B="$Z/.retired/$TS"; mkdir -p "$B"
cp "$Z/lib/gszLibrary.js" "$B/gszLibrary.js"; cp "$Z/lib/data.js" "$B/data.js"
revert(){ cp "$B/gszLibrary.js" "$Z/lib/gszLibrary.js"; cp "$B/data.js" "$Z/lib/data.js"; pm2 restart zayron >/dev/null 2>&1 || true; }
T="$(mktemp -d)"

# --- 1. new gszLibrary.js (raw-preferred) ---
cat > "$Z/lib/gszLibrary.js" <<'GLIB'
'use strict';
// lib/gszLibrary.js — read galaxyzayron's iptv_library and match to zayron servers by name/slug.
// Returns the EXACT numbers galaxyzayron shows on its product cards: raw_* when present, else the
// cleaned *_count (mirrors views/product.ejs line 270). Read-only pool from /opt/gsz/.env. Cached 15 min.
const { Pool } = require('pg');
const fs = require('fs');
let _gp = null;
function gpool() {
  if (_gp) return _gp;
  let env = {};
  try {
    fs.readFileSync('/opt/gsz/.env', 'utf8').split(/\r?\n/).forEach(function (l) {
      var m = l.match(/^([A-Z0-9_]+)\s*=\s*(.*)$/i);
      if (m) env[m[1]] = m[2].replace(/^["']|["']$/g, '').trim();
    });
  } catch (e) { return null; }
  if (!env.DB_NAME) return null;
  _gp = new Pool({ host: env.DB_HOST || '127.0.0.1', port: Number(env.DB_PORT || 5432), user: env.DB_USER, password: env.DB_PASS, database: env.DB_NAME, max: 2, connectionTimeoutMillis: 5000, idleTimeoutMillis: 15000, options: '-c default_transaction_read_only=on' });
  _gp.on('error', function () {});
  return _gp;
}
function norm(s) { return String(s || '').toLowerCase().replace(/[^a-z0-9]/g, '').replace(/iptv|ott|tv/g, ''); }
// galaxyzayron prefers the raw panel total, falling back to the cleaned count only when raw is 0.
function shown(raw, clean) { var r = Number(raw) || 0; return r > 0 ? r : (Number(clean) || 0); }
let _cache = { at: 0, list: [] };
const TTL = 15 * 60 * 1000;
async function load() {
  if (Date.now() - _cache.at < TTL && _cache.list.length) return _cache.list;
  const gp = gpool();
  if (!gp) return _cache.list;
  try {
    const r = await gp.query('SELECT server_key, name, live_count, vod_count, series_count, raw_live, raw_vod, raw_series FROM iptv_library');
    _cache = { at: Date.now(), list: r.rows.map(function (x) { return { nk: norm(x.name), ns: norm(x.server_key), live: shown(x.raw_live, x.live_count), vod: shown(x.raw_vod, x.vod_count), series: shown(x.raw_series, x.series_count) }; }) };
  } catch (e) {}
  return _cache.list;
}
function countsFor(list, sv) {
  if (!list || !list.length) return null;
  var ns = norm(sv.slug), nn = norm(sv.n || sv.name);
  var hit = null, i;
  for (i = 0; i < list.length; i++) { if ((ns && list[i].ns === ns) || (nn && list[i].nk === nn)) { hit = list[i]; break; } }
  if (!hit) { for (i = 0; i < list.length; i++) { var x = list[i]; if ((x.nk && nn && (x.nk.indexOf(nn) === 0 || nn.indexOf(x.nk) === 0)) || (x.ns && ns && (x.ns.indexOf(ns) === 0 || ns.indexOf(x.ns) === 0))) { hit = x; break; } } }
  if (!hit) return null;
  return { live: hit.live, vod: hit.vod, series: hit.series };
}
module.exports = { load, countsFor };
GLIB

# --- 2. patch data.js formatting (both sync blocks) ---
cat > "$T/data_applier.js" <<'APPLY'
'use strict';
const fs = require('fs');
const F = process.argv[2];
let s = fs.readFileSync(F, 'utf8');
const OLD = "        if (_c) { sv.ch = niceNum(_c.live); sv.vod = niceNum(_c.vod); sv.series = niceNum(_c.series); sv.liveCount = _c.live; sv.movieCount = _c.vod; sv.seriesCount = _c.series; }";
const NEW = "        if (_c) { sv.ch = Number(_c.live||0).toLocaleString('en-US'); sv.vod = Number(_c.vod||0).toLocaleString('en-US'); sv.series = Number(_c.series||0).toLocaleString('en-US'); sv.liveCount = _c.live; sv.movieCount = _c.vod; sv.seriesCount = _c.series; }";
const n = s.split(OLD).length - 1;
if (n < 1) { console.error('ABORT: LIBRARY SYNC line not found (n=' + n + ') — data.js unchanged'); process.exit(5); }
if (n > 2) { console.error('ABORT: unexpected ' + n + ' matches — data.js unchanged'); process.exit(5); }
s = s.split(OLD).join(NEW);
fs.writeFileSync(F, s);
console.log('data.js PATCHED OK (' + n + ' sync block(s) set to exact formatting)');
APPLY
node "$T/data_applier.js" "$Z/lib/data.js" || { echo "data.js patch aborted — reverting"; revert; rm -rf "$T"; exit 1; }
rm -rf "$T"

node --check "$Z/lib/gszLibrary.js" || { echo "gszLibrary syntax error — reverting"; revert; exit 1; }
node --check "$Z/lib/data.js" || { echo "data.js syntax error — reverting"; revert; exit 1; }
pm2 restart zayron >/dev/null 2>&1 || pm2 restart zayron
HC=000
for i in $(seq 1 15); do sleep 1; HC=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${ZPORT}/" 2>/dev/null || echo 000); [ "$HC" = "200" ] && break; done
echo "zayron / http=${HC}"
[ "$HC" = "200" ] || { echo "zayron not serving 200 — reverting"; revert; exit 1; }
echo "DONE: zayron.tv now shows galaxyzayron's EXACT raw-preferred IPTV counts. Backup at $B"
echo "Note: counts refresh from galaxyzayron on a 15-min cache, so new values appear within ~15 min of a page load (or immediately after this restart)."
