#!/usr/bin/env bash
# stepZayronFooterFix — correct the no-trial card footer + bot-driven trial, done right this time.
#  Restores the clean pre-breakage files first (deterministic), then:
#   - collapsed card footer wraps; "No Free Trial Available" = calm muted full-width line (SCOPED to .card-f only,
#     so the expanded plans panel stays one row — no more vertical "Full details").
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
cat > "$T/applier_footer.js" <<'APPLY'
'use strict';
// Applied to the CLEAN (pre-breakage) files. F1=site-template.html, F2=lib/data.js. Atomic.
//  - overlap: collapsed card footer wraps; "No Free Trial Available" = muted full-width line (scoped to .card-f only,
//    so the expanded .plans-f stays a single row — fixes the vertical "Full details" bug).
//  - trial sync: server trial follows the reseller bot's live trial.enabled (bot-driven, like galaxyzayron).
const fs = require('fs');
const F1 = process.argv[2], F2 = process.argv[3];
let s1 = fs.readFileSync(F1, 'utf8');
let s2 = fs.readFileSync(F2, 'utf8');
function once(str, s, label) { const n = s.split(str).length - 1; if (n !== 1) { console.error('ABORT: ' + label + ' matched x' + n); process.exit(5); } }

// E1: let the collapsed footer wrap
const E1O = '.card-f{flex-wrap:nowrap!important;gap:8px!important}';
const E1N = '.card-f{flex-wrap:wrap!important;gap:8px!important}';
once(E1O, s1, 'E1 card-f'); s1 = s1.split(E1O).join(E1N);

// E2: muted no-trial chip + full-width ONLY inside .card-f (never .plans-f)
const E2O = '.try.no{background:#FFF0F0;color:#E23;font-weight:700;cursor:default}';
const E2N = '.try.no{background:#EEF2F8;color:#64748B;font-weight:700;cursor:default}\n  .card-f>.try.no{flex:1 0 100%;order:3;text-align:center;margin-top:7px}';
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
console.log('PATCHED OK — scoped no-trial footer (muted) + bot-driven trial sync');
APPLY
node "$T/applier_footer.js" "$H" "$D" || { echo "patch aborted — restoring"; revert; rm -rf "$T"; exit 1; }
rm -rf "$T"
node --check "$D" || { echo "data.js syntax error — reverting"; revert; exit 1; }
grep -q '<!--ZAYRON_DATA-->' "$H" || { echo "ZAYRON_DATA missing — reverting"; revert; exit 1; }
grep -q 'card-f>.try.no{flex:1 0 100%' "$H" || { echo "scoped rule missing — reverting"; revert; exit 1; }
grep -q 'TRIAL SYNC' "$D" || { echo "trial sync missing — reverting"; revert; exit 1; }
grep -q '#FFF0F0' "$H" && { echo "red still present — reverting"; revert; exit 1; } || true
pm2 restart zayron >/dev/null 2>&1 || pm2 restart zayron
HC=000
for i in $(seq 1 15); do sleep 1; HC=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${ZPORT}/" 2>/dev/null || echo 000); [ "$HC" = "200" ] && break; done
echo "zayron / http=${HC}"
[ "$HC" = "200" ] || { echo "zayron not serving 200 — reverting"; revert; exit 1; }
echo "DONE: footer fixed (muted, scoped) + trial bot-driven. Backup at $B"
echo "To undo:  cp $B/site-template.html $H && cp $B/data.js $D && pm2 restart zayron"
