#!/usr/bin/env bash
# stepZayronRenewReact — make zayron.tv react to the NEW gsz-api renew contract (lib/orderWorker.js).
#   NET RULE: a fresh line (dispatch.submit) is created ONLY on a confirmed reason='line_not_found'.
#   - ok / pending / working -> provisioning + poll (unchanged); never a new line
#   - transient | panel_unreachable | bridge exception -> back to 'verified' so the dispatcher retries; never a new line
#   - needs_password -> 'review' hold (note for owner); never a new line
#   - line_not_found -> the ONLY case that falls through to dispatch.submit (fresh line)
#   - any other reason -> 'review' hold; never a new line
# Only lib/orderWorker.js changes (the renewal fallback). Backup + atomic anchored patch (abort if the
# 5-line fallback isn't matched exactly once) + node --check (revert on syntax error) + restart ONLY the
# worker process that loads orderWorker + verify it stays online (revert if it crashes). Website process untouched unless it is the worker.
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

const OLD = `        const sr = await dispatch.submit({ ref: order.ref, sku: rres.sku, plan_key: rres.plan_key, type: rres.type, planLabel: order.plan_label, productName: sv.name });
        if (!sr || sr.ok === false) { await pool.query("UPDATE orders SET status='review', note=$1, updated_at=now() WHERE id=$2", ['Renewal+submit failed: ' + ((sr && (sr.error || sr.reason)) || 'unknown'), order.id]); return { ok: false, error: 'renew submit failed' }; }
        await pool.query("UPDATE orders SET bot_job_id=$1, status='provisioning', updated_at=now() WHERE id=$2", [String(order.id), order.id]);
        log.log('[dispatch]', order.ref, '-> renew fallback submit');
        return { ok: true, jobId: order.ref };`;

const NEW = `        const _reason = (rr && rr.reason) ? String(rr.reason) : '';
        const _transient = !!(rr && (rr.transient === true || _reason === 'panel_unreachable')) || (!_reason && !!(rr && rr.error));
        if (_transient) {
          // temporary panel / bridge issue -> leave 'verified' so the dispatcher retries; never a fresh line
          await pool.query("UPDATE orders SET status='verified', note=$1, updated_at=now() WHERE id=$2", [('Renewal retry: ' + (_reason || (rr && rr.error) || 'transient')).slice(0, 160), order.id]);
          return { ok: false, error: 'renew transient' };
        }
        if (_reason === 'needs_password') {
          await pool.query("UPDATE orders SET status='review', note=$1, updated_at=now() WHERE id=$2", ['Renewal — line needs its password (activation panel); renew by hand or ask the customer', order.id]);
          return { ok: false, error: 'needs password' };
        }
        if (_reason !== 'line_not_found') {
          // unknown / other failure -> hold for review; never a fresh line
          await pool.query("UPDATE orders SET status='review', note=$1, updated_at=now() WHERE id=$2", [('Renewal held: ' + (_reason || 'unknown')).slice(0, 160), order.id]);
          return { ok: false, error: 'renew hold' };
        }
        // confirmed line_not_found -> the ONLY case where provisioning a fresh line is correct
        const sr = await dispatch.submit({ ref: order.ref, sku: rres.sku, plan_key: rres.plan_key, type: rres.type, planLabel: order.plan_label, productName: sv.name });
        if (!sr || sr.ok === false) { await pool.query("UPDATE orders SET status='review', note=$1, updated_at=now() WHERE id=$2", ['Renewal+submit failed: ' + ((sr && (sr.error || sr.reason)) || 'unknown'), order.id]); return { ok: false, error: 'renew submit failed' }; }
        await pool.query("UPDATE orders SET bot_job_id=$1, status='provisioning', updated_at=now() WHERE id=$2", [String(order.id), order.id]);
        log.log('[dispatch]', order.ref, '-> renew fallback submit (line_not_found)');
        return { ok: true, jobId: order.ref };`;

const n = s.split(OLD).length - 1;
if (n !== 1) { console.error('ABORT: renewal fallback block matched x' + n + ' (expected 1)'); process.exit(5); }
s = s.replace(OLD, NEW);
fs.writeFileSync(F, s);
console.log('PATCHED OK');
APPLIEREOF

node "$T/applier.js" "$F" || { echo "patch aborted — nothing changed, website untouched"; rm -rf "$T"; exit 1; }
rm -rf "$T"
node --check "$F" || { echo "syntax error — reverting file (no restart)"; cp "$B/orderWorker.js" "$F"; exit 1; }
grep -q "line_not_found" "$F" || { echo "patch marker missing — reverting file (no restart)"; cp "$B/orderWorker.js" "$F"; exit 1; }
echo "file patched + node --check OK."

# --- restart ONLY the pm2 app that loads orderWorker (detected), verify it stays online ---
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
