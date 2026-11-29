#!/usr/bin/env bash
# stepZayronTrialSync — two fixes on zayron.tv:
#  1) views/site-template.html: "No Free Trial Available" no longer overlaps the price (full-width line under it).
#  2) lib/data.js: each server's trial follows the reseller bot's live trial.enabled (bot-driven, like galaxyzayron)
#     — turn a trial off in the bot and it disappears here too. Owner's local off-switch still wins. gszApi caches 60s.
#  Backup both + atomic patch (aborts untouched on any miss) + node --check data.js + structure sanity + pm2 restart
#  zayron + health 200 + auto-revert.
set -e
Z=/opt/zayron; cd "$Z"
ZPORT=$(grep -E '^PORT=' .env 2>/dev/null | head -1 | cut -d= -f2 | tr -d ' "'\''' ); ZPORT=${ZPORT:-3500}
H="$Z/views/site-template.html"; D="$Z/lib/data.js"
TS=$(date +%s); B="$Z/.retired/$TS"; mkdir -p "$B"; cp "$H" "$B/site-template.html"; cp "$D" "$B/data.js"
revert(){ cp "$B/site-template.html" "$H"; cp "$B/data.js" "$D"; pm2 restart zayron >/dev/null 2>&1 || true; }
T="$(mktemp -d)"
cat > "$T/applier_trialfix.js" <<'APPLY'
'use strict';
// Two fixes, atomic across both files (writes only if every anchor matches exactly once):
//  F1 = site-template.html : footer wraps; "No Free Trial Available" becomes a full-width line under the price.
//  F2 = data.js           : server trial follows the reseller bot's live trial.enabled (bot-driven, like galaxyzayron).
const fs = require('fs');
const F1 = process.argv[2]; // views/site-template.html
const F2 = process.argv[3]; // lib/data.js
let s1 = fs.readFileSync(F1, 'utf8');
let s2 = fs.readFileSync(F2, 'utf8');
function once(str, s, label) { const n = s.split(str).length - 1; if (n !== 1) { console.error('ABORT: ' + label + ' matched x' + n + ' (expected 1)'); process.exit(5); } }

// ---- F1: overlap fix ----
const C1O = '.card-f{flex-wrap:nowrap!important;gap:8px!important}';
const C1N = '.card-f{flex-wrap:wrap!important;gap:8px!important}';
once(C1O, s1, 'CSS card-f nowrap'); s1 = s1.split(C1O).join(C1N);

const C2O = '.try.no{background:#FFF0F0;color:#E23;font-weight:700;cursor:default}';
const C2N = '.try.no{background:#FFF0F0;color:#E23;font-weight:700;cursor:default;flex:1 0 100%;text-align:center;margin-top:7px;order:3}';
once(C2O, s1, 'CSS try.no'); s1 = s1.split(C2O).join(C2N);

// ---- F2: bot-driven trial gate (insert before the token-resolution pass) ----
const D_ANCHOR = "  // tokens resolved AFTER the library sync, so descriptions use galaxyzayron's exact numbers";
const D_BLOCK = [
  "  // TRIAL SYNC — a server's \"Get Free Trial\" follows the reseller bot's live trial.enabled (like galaxyzayron):",
  "  // when a trial is turned off in the bot it disappears here too. The owner's local off-switch still wins. gszApi caches 60s.",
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
console.log('PATCHED OK — overlap fix + bot-driven trial sync');
APPLY
node "$T/applier_trialfix.js" "$H" "$D" || { echo "patch aborted — nothing changed"; revert; rm -rf "$T"; exit 1; }
rm -rf "$T"
node --check "$D" || { echo "data.js syntax error — reverting"; revert; exit 1; }
for mark in '<!--ZAYRON_DATA-->' 'id="servers"' '.try.no' 'flex-wrap:wrap!important'; do grep -q "$mark" "$H" || { echo "MISSING: $mark — reverting"; revert; exit 1; }; done
grep -q 'TRIAL SYNC' "$D" || { echo "trial sync missing — reverting"; revert; exit 1; }
pm2 restart zayron >/dev/null 2>&1 || pm2 restart zayron
HC=000
for i in $(seq 1 15); do sleep 1; HC=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${ZPORT}/" 2>/dev/null || echo 000); [ "$HC" = "200" ] && break; done
echo "zayron / http=${HC}"
[ "$HC" = "200" ] || { echo "zayron not serving 200 — reverting"; revert; exit 1; }
echo "DONE: overlap fixed + trial now bot-driven. Backup at $B"
echo "To undo:  cp $B/site-template.html $H && cp $B/data.js $D && pm2 restart zayron"
