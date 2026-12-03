#!/usr/bin/env bash
# stepGszOwnerCredFix — fix the owner-bot delivery credential block.
#  The old parser dumped everything after the email into "Password", so a multi-field profile
#  (Prime Password / Screen No / Screen Pin) rendered as "*Password:* Prime Password: 123456" with
#  the screen lines trailing. Replace it with renderCreds(): each "Label: value" line becomes its
#  own clean bullet; the simple "email:password" case still shows Email + Password.
#  Only /opt/gsz/routes/whatsapp.js changes. Backup + atomic patch (abort if anchors off) + node --check
#  + pm2 restart gsz + health 200 + auto-revert. Bot process + zayron untouched.
set -e
G=/opt/gsz; cd "$G"
PORT=$(grep -E '^PORT=' .env 2>/dev/null | head -1 | cut -d= -f2 | tr -d ' "'\''' ); PORT=${PORT:-3900}
F="$G/routes/whatsapp.js"
TS=$(date +%s); B="$G/.retired/$TS"; mkdir -p "$B"; cp "$F" "$B/whatsapp.js"
revert(){ cp "$B/whatsapp.js" "$F"; pm2 restart gsz >/dev/null 2>&1 || true; }
T="$(mktemp -d)"

cat > "$T/applier.js" <<'APPLY'
'use strict';
const fs = require('fs');
const FILE = process.argv[2];
let s = fs.readFileSync(FILE, 'utf8');
let lines = s.split('\n');

// ---- E1: replace the parseCreds definition line with renderCreds ----
const i1 = lines.findIndex(l => l.includes('const parseCreds = function (payload)'));
if (i1 < 0) { console.error('ABORT: parseCreds def not found'); process.exit(5); }
if (lines.filter(l => l.includes('const parseCreds = function (payload)')).length !== 1) { console.error('ABORT: parseCreds def not unique'); process.exit(5); }
const RENDER = [
"    const renderCreds = function (payload) {",
"      var raw = String(payload || '').trim();",
"      if (!raw) return [];",
"      var lines = raw.split(/\\r?\\n/).map(function (x) { return x.trim(); }).filter(Boolean);",
"      if (lines.length === 1) {",
"        var one = lines[0];",
"        var e1 = (one.match(/[^\\s:|,]+@[^\\s:|,]+\\.[^\\s:|,]+/) || [null])[0];",
"        if (e1 && !/[:：]\\s*\\S+\\s*[:：]/.test(one)) {",
"          var after = one.slice(one.indexOf(e1) + e1.length).replace(/^[\\s:|,\\-]+/, '').trim();",
"          lines = ['Email: ' + e1];",
"          if (after) lines.push('Password: ' + after);",
"        }",
"      }",
"      var out = [];",
"      lines.forEach(function (ln) {",
"        if (/^[^\\s:|,]+@[^\\s:|,]+\\.[^\\s:|,]+$/.test(ln)) { out.push('• *Email:* ' + ln); return; }",
"        var m = ln.match(/^([A-Za-z][A-Za-z0-9 _\\/\\.-]{0,28}?)\\s*[:：]\\s*(.+)$/);",
"        if (m) { out.push('• *' + m[1].trim() + ':* ' + m[2].trim()); return; }",
"        out.push('• ' + ln);",
"      });",
"      return out;",
"    };"
].join('\n');
lines[i1] = RENDER;

// ---- E2: replace the deliveryCard 3-line credential block ----
const j = lines.findIndex(l => l.trim() === 'var c = parseCreds(o.payload);');
if (j < 0) { console.error('ABORT: deliveryCard cred block not found'); process.exit(5); }
if (!lines[j + 1] || !lines[j + 1].includes('c.email') || !lines[j + 2] || !lines[j + 2].includes('Login:')) { console.error('ABORT: deliveryCard block shape unexpected'); process.exit(5); }
const NEWC = [
"      var credLines = renderCreds(o.payload);",
"      if (credLines.length) { credLines.forEach(function (x) { L.push(x); }); }",
"      else { L.push('• *Login:*'); L.push(String(o.payload || '').trim()); }"
];
lines.splice(j, 3, ...NEWC);

fs.writeFileSync(FILE, lines.join('\n'));
console.log('PATCHED OK');
APPLY

node "$T/applier.js" "$F" || { echo "patch aborted — nothing changed"; revert; rm -rf "$T"; exit 1; }
rm -rf "$T"
node --check "$F" || { echo "syntax error — reverting"; revert; exit 1; }
grep -q 'renderCreds' "$F" || { echo "renderCreds missing — reverting"; revert; exit 1; }
pm2 restart gsz >/dev/null 2>&1 || pm2 restart gsz
HC=000
for i in $(seq 1 15); do sleep 1; HC=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${PORT}/" 2>/dev/null || echo 000); [ "$HC" = "200" ] && break; done
echo "gsz / http=${HC}"
[ "$HC" = "200" ] || { echo "gsz not serving 200 — reverting"; revert; exit 1; }
echo "DONE: owner delivery credentials now render as clean labelled bullets. Backup at $B"
echo "Re-sell that Prime profile from the bot (menu / sell <id>) to see the new login block."
