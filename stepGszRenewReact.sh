#!/usr/bin/env bash
# stepGszRenewReact — make galaxyzayron.store react to the NEW gsz-api /api/renew contract.
#   NET RULE: a fresh line is created ONLY on a confirmed reason='line_not_found'.
#   - ok / pending / working  -> delivering + poll (wait); never a new line
#   - transient | panel_unreachable | API exception -> keep 'paid' so the drainer retries; never a new line
#   - needs_password -> hold (failed + renew_needs_password note); never a new line
#   - line_not_found -> the ONLY case that drops renew_line and provisions a fresh line
#   - any other reason -> hold (failed + renew_hold:<reason>); never a new line
# Only routes/checkout.js changes (the renew_line decision block). Backup + atomic anchored patch
# (abort if the block isn't matched exactly once) + node --check + pm2 restart gsz + health 200 + auto-revert.
set -e
G=/opt/gsz; cd "$G"
PORT=$(grep -E '^PORT=' .env 2>/dev/null | head -1 | cut -d= -f2 | tr -d ' "'\''' ); PORT=${PORT:-3900}
F="$G/routes/checkout.js"
TS=$(date +%s); B="$G/.retired/$TS"; mkdir -p "$B"; cp "$F" "$B/checkout.js"
revert(){ cp "$B/checkout.js" "$F"; pm2 restart gsz >/dev/null 2>&1 || true; }
T="$(mktemp -d)"

cat > "$T/applier.js" <<'APPLIEREOF'
'use strict';
const fs = require('fs');
const F = process.argv[2];
let s = fs.readFileSync(F, 'utf8');

const OLD = `        let _renewOk = false;
        try {
          const _rl = _ofR.renew_line;
          const _ru = String(_rl.username || '').replace(/<[^>]*>/g, '').replace(/\\s+/g, ' ').trim();
          const rr = await botapi.renew({
            renewal_id: 'ren-' + o.order_no,
            sku: o.bot_sku,
            username: _ru,
            raw: String(_rl.raw || '').replace(/<[^>]*>/g, ''),
            plan_key: o.bot_plan_key,
            version: String(_rl.version || 'family').replace(/<[^>]*>/g, '').trim().toLowerCase()
          });
          if (!(rr && rr.ok === false)) {
            await pool.query("UPDATE orders SET status='delivering', bot_order_id=$1 WHERE id=$2", [String((rr && rr.request_id) || ('ren-' + o.order_no)), o.id]);
            await pollOnce(o.order_no);
            _renewOk = true;
          }
        } catch (e) {
          await pool.query('UPDATE orders SET claim_result=$1 WHERE id=$2', [('renew_err:' + e.message).slice(0, 80), o.id]);
        }
        if (_renewOk) return;`;

const NEW = `        let _renewDone = false, _renewFell = false;
        try {
          const _rl = _ofR.renew_line;
          const _ru = String(_rl.username || '').replace(/<[^>]*>/g, '').replace(/\\s+/g, ' ').trim();
          const rr = await botapi.renew({
            renewal_id: 'ren-' + o.order_no,
            sku: o.bot_sku,
            username: _ru,
            raw: String(_rl.raw || '').replace(/<[^>]*>/g, ''),
            plan_key: o.bot_plan_key,
            version: String(_rl.version || 'family').replace(/<[^>]*>/g, '').trim().toLowerCase()
          });
          const _reason = (rr && rr.reason) ? String(rr.reason) : '';
          const _transient = !!(rr && (rr.transient === true || _reason === 'panel_unreachable'));
          if (!(rr && rr.ok === false)) {
            // accepted / pending / working -> wait for async status; NEVER create a new line here
            await pool.query("UPDATE orders SET status='delivering', bot_order_id=$1 WHERE id=$2", [String((rr && rr.request_id) || ('ren-' + o.order_no)), o.id]);
            await pollOnce(o.order_no);
            _renewDone = true;
          } else if (_transient) {
            // temporary panel issue -> keep the order paid so the drainer retries; never a new line
            await pool.query("UPDATE orders SET status='paid', claim_result=$1 WHERE id=$2", [('renew_retry:' + (_reason || 'transient')).slice(0, 80), o.id]);
            _renewDone = true;
          } else if (_reason === 'needs_password') {
            // activation line needs its password -> hold for owner; never a new line
            await pool.query("UPDATE orders SET status='failed', claim_result='renew_needs_password' WHERE id=$1", [o.id]);
            _renewDone = true;
          } else if (_reason === 'line_not_found') {
            // the ONLY case where provisioning a fresh line is correct
            _renewFell = true;
          } else {
            // unknown / other failure -> hold, do NOT create a new line
            await pool.query("UPDATE orders SET status='failed', claim_result=$1 WHERE id=$2", [('renew_hold:' + (_reason || 'unknown')).slice(0, 80), o.id]);
            _renewDone = true;
          }
        } catch (e) {
          // could not reach the renew API -> transient; keep paid for the drainer to retry, never a new line
          await pool.query("UPDATE orders SET status='paid', claim_result=$1 WHERE id=$2", [('renew_retry:' + e.message).slice(0, 80), o.id]);
          _renewDone = true;
        }
        if (_renewDone) return;
        if (!_renewFell) return;`;

const n = s.split(OLD).length - 1;
if (n !== 1) { console.error('ABORT: renew_line decision block matched x' + n + ' (expected 1)'); process.exit(5); }
s = s.replace(OLD, NEW);
fs.writeFileSync(F, s);
console.log('PATCHED OK');
APPLIEREOF

node "$T/applier.js" "$F" || { echo "patch aborted — nothing changed"; revert; rm -rf "$T"; exit 1; }
rm -rf "$T"
node --check "$F" || { echo "syntax error — reverting"; revert; exit 1; }
grep -q "_renewFell" "$F" || { echo "patch marker missing — reverting"; revert; exit 1; }
grep -q "renew_needs_password" "$F" || { echo "needs_password branch missing — reverting"; revert; exit 1; }

pm2 restart gsz >/dev/null 2>&1 || pm2 restart gsz
HC=000
for i in $(seq 1 15); do sleep 1; HC=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${PORT}/" 2>/dev/null || echo 000); [ "$HC" = "200" ] && break; done
echo "gsz / http=${HC}"
[ "$HC" = "200" ] || { echo "gsz not serving 200 — reverting"; revert; exit 1; }
echo "DONE: GSZ renewal now creates a new line ONLY on confirmed line_not_found. Backup at $B"
