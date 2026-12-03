#!/usr/bin/env bash
# stepGszCustCredFix — customer WhatsApp delivery renders own-inventory credentials as clean
# labelled bullets (same premium format as the owner console). Adds a shared lib/credrender.js
# and routes the customer `credentials` var through it in BOTH delivery paths.
#  - delivered_credentials storage is UNCHANGED (claim/replace + on-site page read it raw).
#  - only the WhatsApp message var is formatted at send time; falls back to raw on any error.
# Files: NEW lib/credrender.js, routes/checkout.js, lib/deliver.js.
# Backup + atomic patch (abort if anchors off) + node --check + pm2 restart gsz + health 200 + auto-revert.
set -e
G=/opt/gsz; cd "$G"
PORT=$(grep -E '^PORT=' .env 2>/dev/null | head -1 | cut -d= -f2 | tr -d ' "'\''' ); PORT=${PORT:-3900}
CK="$G/routes/checkout.js"; DV="$G/lib/deliver.js"; CR="$G/lib/credrender.js"
TS=$(date +%s); B="$G/.retired/$TS"; mkdir -p "$B"
cp "$CK" "$B/checkout.js"; cp "$DV" "$B/deliver.js"; [ -f "$CR" ] && cp "$CR" "$B/credrender.js"
revert(){ cp "$B/checkout.js" "$CK"; cp "$B/deliver.js" "$DV"; [ -f "$B/credrender.js" ] && cp "$B/credrender.js" "$CR" || rm -f "$CR"; pm2 restart gsz >/dev/null 2>&1 || true; }

# ---- shared helper ----
cat > "$CR" <<'CRJS'
'use strict';
/* Clean credential renderer shared by website + bot deliveries.
   Turns a stored credential blob (one unit's payload / delivered_credentials) into a premium
   WhatsApp block: each "Label: value" line becomes "• *Label:* value"; a bare email becomes
   "• *Email:* ...", and a simple "email:password" is split into Email + Password. */
function waBlock(payload) {
  var raw = String(payload == null ? '' : payload).trim();
  if (!raw) return '';
  var lines = raw.split(/\r?\n/).map(function (x) { return x.trim(); }).filter(Boolean);
  if (lines.length === 1) {
    var one = lines[0];
    var e1 = (one.match(/[^\s:|,]+@[^\s:|,]+\.[^\s:|,]+/) || [null])[0];
    if (e1 && !/[:：]\s*\S+\s*[:：]/.test(one)) {
      var after = one.slice(one.indexOf(e1) + e1.length).replace(/^[\s:|,\-]+/, '').trim();
      lines = ['Email: ' + e1];
      if (after) lines.push('Password: ' + after);
    }
  }
  var out = [];
  lines.forEach(function (ln) {
    if (/^[^\s:|,]+@[^\s:|,]+\.[^\s:|,]+$/.test(ln)) { out.push('• *Email:* ' + ln); return; }
    var m = ln.match(/^([A-Za-z][A-Za-z0-9 _\/\.-]{0,28}?)\s*[:：]\s*(.+)$/);
    if (m) { out.push('• *' + m[1].trim() + ':* ' + m[2].trim()); return; }
    out.push('• ' + ln);
  });
  return out.join('\n');
}
function rows(payload) {
  var b = waBlock(payload); if (!b) return [];
  return b.split('\n').map(function (l) {
    var m = l.replace(/^•\s*/, '').match(/^\*([^*]+):\*\s*([\s\S]*)$/);
    return m ? { label: m[1].trim(), value: m[2].trim() } : { label: '', value: l.replace(/^•\s*/, '') };
  });
}
module.exports = { waBlock: waBlock, rows: rows };
CRJS
node --check "$CR" || { echo "credrender.js syntax error — reverting"; revert; exit 1; }

# ---- patch the two WhatsApp delivery vars ----
cat > "$B/applier.js" <<'APPLY'
'use strict';
const fs = require('fs');
function once(s, str, label) { const n = s.split(str).length - 1; if (n !== 1) { console.error('ABORT: ' + label + ' matched x' + n); process.exit(5); } }

// checkout.js — no-space anchor
const CKf = process.argv[2];
let ck = fs.readFileSync(CKf, 'utf8');
const CKO = "credentials:o.delivered_credentials||''";
const CKN = "credentials:(function(v){try{return require('../lib/credrender').waBlock(v);}catch(e){return String(v==null?'':v);}})(o.delivered_credentials)";
once(ck, CKO, 'checkout credentials var'); ck = ck.split(CKO).join(CKN);
fs.writeFileSync(CKf, ck);

// deliver.js — spaced anchor
const DVf = process.argv[3];
let dv = fs.readFileSync(DVf, 'utf8');
const DVO = "credentials: o.delivered_credentials || ''";
const DVN = "credentials: (function(v){try{return require('./credrender').waBlock(v);}catch(e){return String(v==null?'':v);}})(o.delivered_credentials)";
once(dv, DVO, 'deliver credentials var'); dv = dv.split(DVO).join(DVN);
fs.writeFileSync(DVf, dv);
console.log('PATCHED OK');
APPLY
node "$B/applier.js" "$CK" "$DV" || { echo "patch aborted"; revert; exit 1; }
node --check "$CK" || { echo "checkout.js syntax error — reverting"; revert; exit 1; }
node --check "$DV" || { echo "deliver.js syntax error — reverting"; revert; exit 1; }
grep -q "require('../lib/credrender')" "$CK" || { echo "checkout patch missing — reverting"; revert; exit 1; }
grep -q "require('./credrender')" "$DV" || { echo "deliver patch missing — reverting"; revert; exit 1; }

pm2 restart gsz >/dev/null 2>&1 || pm2 restart gsz
HC=000
for i in $(seq 1 15); do sleep 1; HC=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${PORT}/" 2>/dev/null || echo 000); [ "$HC" = "200" ] && break; done
echo "gsz / http=${HC}"
[ "$HC" = "200" ] || { echo "gsz not serving 200 — reverting"; revert; exit 1; }
echo "DONE: customer WhatsApp delivery now renders clean labelled credentials. Backup at $B"
