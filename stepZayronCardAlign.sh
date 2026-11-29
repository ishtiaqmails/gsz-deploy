#!/usr/bin/env bash
# stepZayronCardAlign — make EVERY product card's price line up, trial and no-trial alike.
#  Same deterministic base as the footer fix: restore the clean pre-breakage files first, then apply:
#   - collapsed footer becomes a column: price row on top, ONE full-width action chip below (every card).
#   - that action chip is a fixed-height centred box, so "No Free Trial Available" (2 lines) and
#     "Plans ->" (1 line) are the SAME height -> all prices sit on the same baseline, in sequence.
#   - "No Free Trial Available" stays calm muted (never red); hover keeps it muted.
#   - the expanded plans panel (.plans-f) is left as a single row and only allowed to wrap cleanly.
#   - server trial follows the reseller bot's live trial.enabled (bot-driven, like galaxyzayron).
#  Backup + atomic patch + node --check + sanity + pm2 restart + health 200 + auto-revert.
set -e
Z=/opt/zayron; cd "$Z"
ZPORT=$(grep -E '^PORT=' .env 2>/dev/null | head -1 | cut -d= -f2 | tr -d ' "'\''' ); ZPORT=${ZPORT:-3500}
H="$Z/views/site-template.html"; D="$Z/lib/data.js"
CLEAN=/opt/zayron/.retired/1795971230
[ -f "$CLEAN/site-template.html" ] && [ -f "$CLEAN/data.js" ] || { echo "clean backup $CLEAN missing — abort"; exit 1; }
echo "restoring clean pre-breakage files from $CLEAN ..."
cp "$CLEAN/site-template.html" "$H"; cp "$CLEAN/data.js" "$D"
TS=$(date +%s); B="$Z/.retired/$TS"; mkdir -p "$B"; cp "$H" "$B/site-template.html"; cp "$D" "$B/data.js"
revert(){ cp "$B/site-template.html" "$H"; cp "$B/data.js" "$D"; pm2 restart zayron >/dev/null 2>&1 || true; }
T="$(mktemp -d)"
cat > "$T/applier_align.js" <<'APPLY'
'use strict';
// Applied to the CLEAN (pre-breakage) files. F1=site-template.html, F2=lib/data.js. Atomic.
//  - alignment: collapsed footer -> column (price row + full-width fixed-height action), so trial and
//    no-trial cards are the same height and every price lines up. Scoped to .card-f (never .plans-f).
//  - trial sync: server trial follows the reseller bot's live trial.enabled (bot-driven, like galaxyzayron).
const fs = require('fs');
const F1 = process.argv[2], F2 = process.argv[3];
let s1 = fs.readFileSync(F1, 'utf8');
let s2 = fs.readFileSync(F2, 'utf8');
function once(str, s, label) { const n = s.split(str).length - 1; if (n !== 1) { console.error('ABORT: ' + label + ' matched x' + n); process.exit(5); } }

// E1: collapsed footer becomes a stacked column (was a nowrap row)
const E1O = '.card-f{flex-wrap:nowrap!important;gap:8px!important}';
const E1N = '.card-f{flex-direction:column!important;align-items:stretch!important;gap:9px!important}';
once(E1O, s1, 'E1 card-f'); s1 = s1.split(E1O).join(E1N);

// E2: muted no-trial chip + equal-height full-width action for BOTH variants, scoped to .card-f only
//     (the expanded .plans-f is untouched here, so it stays a single row).
const E2O = '.try.no{background:#FFF0F0;color:#E23;font-weight:700;cursor:default}';
const E2N = [
  '.try.no{background:#EEF2F8;color:#64748B;font-weight:700;cursor:default}',
  '  .card-f>.cardhint,.card-f>.try.no{display:flex!important;align-items:center;justify-content:center;width:100%;min-height:42px;text-align:center;line-height:1.2;padding:6px 10px!important;border-radius:12px!important;box-sizing:border-box}',
  '  .plans-f{flex-wrap:wrap;row-gap:7px}',
  '  .plans-f a{white-space:nowrap}'
].join('\n');
once(E2O, s1, 'E2 try.no'); s1 = s1.split(E2O).join(E2N);

// E3: keep the muted colour on hover (no red)
const E3O = '.card:hover .try.no{background:#FFF0F0;color:#E23}';
const E3N = '.card:hover .try.no{background:#EEF2F8;color:#64748B}';
once(E3O, s1, 'E3 hover try.no'); s1 = s1.split(E3O).join(E3N);

// F2: bot-driven trial gate (insert before the token-resolution pass)
const D_ANCHOR = "  // tokens resolved AFTER the library sync, so descriptions use galaxyzayron's exact numbers";
const D_BLOCK = [
  "  // TRIAL SYNC — a server's trial follows the reseller bot's live trial.enabled (like galaxyzayron): when a trial",
  "  // is turned off in the bot it disappears here too. The owner's local off-switch still wins. gszApi caches 60s.",
  "  try {",
  "    const _gszApi = require('./gszApi');",
  "    const _pr = (_gszApi && _gszApi.getProducts) ? await _gszApi.getProducts() : null;",
  "    const _plist = Array.isArray(_pr) ? _pr : ((_pr && Array.isArray(_pr.products)) ? _pr.products : []);",
  "    if (_plist.length) {",
  "      const _bt = {};",
  "      _plist.forEach(function (p) { if (p && p.sku) { var t = p.trial; _bt[String(p.sku)] = (t && typeof t === 'object') ? (t.enabled === true) : (t === true); } });",
  "      SERVERS.forEach(function (sv) { var sku = sv.bot_sku || ''; if (sku && Object.prototype.hasOwnProperty.call(_bt, sku)) sv.trial = sv.trial && _bt[sku]; });",
  "    }",
  "  } catch (e) { /* reseller bot unreachable — keep the manual flags */ }",
  ""
].join('\n');
once(D_ANCHOR, s2, 'data.js anchor'); s2 = s2.split(D_ANCHOR).join(D_BLOCK + D_ANCHOR);

fs.writeFileSync(F1, s1);
fs.writeFileSync(F2, s2);
console.log('PATCHED OK — equal-height full-width action (prices aligned) + bot-driven trial sync');
APPLY
node "$T/applier_align.js" "$H" "$D" || { echo "patch aborted — restoring"; revert; rm -rf "$T"; exit 1; }
rm -rf "$T"
node --check "$D" || { echo "data.js syntax error — reverting"; revert; exit 1; }
grep -q '<!--ZAYRON_DATA-->' "$H" || { echo "ZAYRON_DATA missing — reverting"; revert; exit 1; }
grep -q 'card-f>.cardhint,.card-f>.try.no{display:flex' "$H" || { echo "equal-height action rule missing — reverting"; revert; exit 1; }
grep -q 'flex-direction:column!important;align-items:stretch' "$H" || { echo "column footer rule missing — reverting"; revert; exit 1; }
grep -q 'TRIAL SYNC' "$D" || { echo "trial sync missing — reverting"; revert; exit 1; }
grep -q '#FFF0F0' "$H" && { echo "red still present — reverting"; revert; exit 1; } || true
pm2 restart zayron >/dev/null 2>&1 || pm2 restart zayron
HC=000
for i in $(seq 1 15); do sleep 1; HC=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${ZPORT}/" 2>/dev/null || echo 000); [ "$HC" = "200" ] && break; done
echo "zayron / http=${HC}"
[ "$HC" = "200" ] || { echo "zayron not serving 200 — reverting"; revert; exit 1; }
echo "DONE: card prices aligned (equal-height action) + trial bot-driven. Backup at $B"
echo "To undo:  cp $B/site-template.html $H && cp $B/data.js $D && pm2 restart zayron"
