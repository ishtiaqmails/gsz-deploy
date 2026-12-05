#!/usr/bin/env bash
# stepZayronRenewReact — make zayron.tv react to the NEW gsz-api renew contract (lib/orderWorker.js).
#   NET RULE: a fresh line (dispatch.submit) is created ONLY on a confirmed reason='line_not_found'.
#   - ok / pending / working -> provisioning + poll (unchanged); never a new line
#   - transient | panel_unreachable | bridge exception -> back to 'verified' so the dispatcher retries; never a new line
#   - needs_password -> 'review' hold (note for owner); never a new line
#   - line_not_found -> the ONLY case that falls through to dispatch.submit (fresh line)
#   - any other reason -> 'review' hold; never a new line
# Token-anchored patch (whitespace-insensitive): replaces ONLY the 5-line renewal fallback, aborts if
# its markers aren't found exactly once, skips if already patched. Backup + node --check (revert file,
# no restart, on any issue) + restart ONLY the pm2 app that loads orderWorker + verify it stays online.
set -e
Z=/opt/zayron; cd "$Z"
F="$Z/lib/orderWorker.js"
[ -f "$F" ] || { echo "no $F — aborting"; exit 1; }
TS=$(date +%s); B="$Z/.retired/$TS"; mkdir -p "$B"; cp "$F" "$B/orderWorker.js"
T="$(mktemp -d)"

cat > "$T/applier.js" <<'APPLIEREOF'
'use strict';
const fs = require('fs');
const F = process.argv[2];
let s = fs.readFileSync(F, 'utf8');

if (s.indexOf('line_not_found') >= 0) { console.log('ALREADY PATCHED'); process.exit(0); }

const startTok = 'const sr = await dispatch.submit({ ref: order.ref';
const marker   = '-> renew fallback submit';
const endTok   = 'return { ok: true, jobId: order.ref };';

if (s.split(startTok).length - 1 !== 1) { console.error('ABORT: fallback submit start not unique'); process.exit(5); }
const mi = s.indexOf(marker);
if (mi < 0) { console.error('ABORT: fallback marker not found'); process.exit(5); }
const si = s.lastIndexOf(startTok, mi);
if (si < 0) { console.error('ABORT: fallback start not before marker'); process.exit(5); }
const lineStart = s.lastIndexOf('\n', si) + 1;
const indent = s.slice(lineStart, si);
if (!/^[ \t]*$/.test(indent)) { console.error('ABORT: start line has unexpected prefix'); process.exit(5); }
const ei = s.indexOf(endTok, mi);
if (ei < 0) { console.error('ABORT: fallback end not found'); process.exit(5); }
const endPos = ei + endTok.length;

const L = [
  "const _reason = (rr && rr.reason) ? String(rr.reason) : '';",
  "const _transient = !!(rr && (rr.transient === true || _reason === 'panel_unreachable')) || (!_reason && !!(rr && rr.error));",
  "if (_transient) {",
  "  await pool.query(\"UPDATE orders SET status='verified', note=$1, updated_at=now() WHERE id=$2\", [('Renewal retry: ' + (_reason || (rr && rr.error) || 'transient')).slice(0, 160), order.id]);",
  "  return { ok: false, error: 'renew transient' };",
  "}",
  "if (_reason === 'needs_password') {",
  "  await pool.query(\"UPDATE orders SET status='review', note=$1, updated_at=now() WHERE id=$2\", ['Renewal - line needs its password (activation panel); renew by hand or ask the customer', order.id]);",
  "  return { ok: false, error: 'needs password' };",
  "}",
  "if (_reason !== 'line_not_found') {",
  "  await pool.query(\"UPDATE orders SET status='review', note=$1, updated_at=now() WHERE id=$2\", [('Renewal held: ' + (_reason || 'unknown')).slice(0, 160), order.id]);",
  "  return { ok: false, error: 'renew hold' };",
  "}",
  "const sr = await dispatch.submit({ ref: order.ref, sku: rres.sku, plan_key: rres.plan_key, type: rres.type, planLabel: order.plan_label, productName: sv.name });",
  "if (!sr || sr.ok === false) { await pool.query(\"UPDATE orders SET status='review', note=$1, updated_at=now() WHERE id=$2\", ['Renewal+submit failed: ' + ((sr && (sr.error || sr.reason)) || 'unknown'), order.id]); return { ok: false, error: 'renew submit failed' }; }",
  "await pool.query(\"UPDATE orders SET bot_job_id=$1, status='provisioning', updated_at=now() WHERE id=$2\", [String(order.id), order.id]);",
  "log.log('[dispatch]', order.ref, '-> renew fallback submit (line_not_found)');",
  "return { ok: true, jobId: order.ref };"
];
const NEW = L.map(function (l) { return l === '' ? '' : (indent + l); }).join('\n');
s = s.slice(0, lineStart) + NEW + s.slice(endPos);
fs.writeFileSync(F, s);
console.log('PATCHED OK');
APPLIEREOF

OUT=$(node "$T/applier.js" "$F") || { echo "$OUT"; echo "patch aborted — nothing changed, website untouched"; rm -rf "$T"; exit 1; }
echo "$OUT"; rm -rf "$T"
if [ "$OUT" = "ALREADY PATCHED" ]; then echo "No change needed."; exit 0; fi
node --check "$F" || { echo "syntax error — reverting file (no restart)"; cp "$B/orderWorker.js" "$F"; exit 1; }
grep -q "line_not_found" "$F" || { echo "patch marker missing — reverting file (no restart)"; cp "$B/orderWorker.js" "$F"; exit 1; }
echo "file patched + node --check OK."

online(){ pm2 jlist 2>/dev/null | node -e 'let d="";process.stdin.on("data",c=>d+=c).on("end",()=>{let a=[];try{a=JSON.parse(d)}catch(e){};const h=a.find(x=>x.name===process.argv[1]);process.stdout.write(h&&h.pm2_env&&h.pm2_env.status==="online"?"online":"down");});' "$1"; }

MAP=$(cd "$Z" && grep -rlsE "orderWorker" --include=*.js . 2>/dev/null | grep -viE "node_modules|(^|/)lib/orderWorker\.js$" | sed 's#^\./#'"$Z"'/#')
TARGET=$(pm2 jlist 2>/dev/null | node -e 'let d="";process.stdin.on("data",c=>d+=c).on("end",()=>{let a=[];try{a=JSON.parse(d)}catch(e){};const reqs=(process.argv[1]||"").split("\n").filter(Boolean);const h=a.find(x=>x.pm2_env&&reqs.includes(x.pm2_env.pm_exec_path));process.stdout.write(h?h.name:"");});' "$MAP")
[ -z "$TARGET" ] && pm2 describe zayron-orders >/dev/null 2>&1 && TARGET="zayron-orders"

if [ -z "$TARGET" ]; then
  echo "DONE (file only): patched + checked, backup at $B."
  echo "Could not auto-detect the worker process — run 'pm2 ls' and restart the one that runs order dispatch so the change loads."
  exit 0
fi

pm2 restart "$TARGET" >/dev/null 2>&1 || pm2 restart "$TARGET"
ST=down; for i in $(seq 1 10); do sleep 1; ST=$(online "$TARGET"); [ "$ST" = "online" ] && break; done
echo "pm2 $TARGET -> $ST"
if [ "$ST" != "online" ]; then echo "worker did not come back online — reverting + restarting"; cp "$B/orderWorker.js" "$F"; pm2 restart "$TARGET" >/dev/null 2>&1 || true; exit 1; fi
HC=$(curl -s -o /dev/null -w "%{http_code}" "https://zayron.tv/" 2>/dev/null || echo "n/a"); echo "zayron.tv public -> $HC (info only)"
echo "DONE: zayron renewal now creates a new line ONLY on confirmed line_not_found. Restarted: $TARGET. Backup at $B"
