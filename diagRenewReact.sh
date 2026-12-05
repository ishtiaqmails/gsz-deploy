#!/usr/bin/env bash
# diagRenewReact.sh — READ-ONLY. Dump the EXACT site code that reacts to gsz-api /api/renew
# and /api/renew-status, plus the order drainer/worker that would re-process an order, on
# BOTH sites — so the new reason/transient branching (new line ONLY on line_not_found) can be
# patched precisely without guessing anchors. No writes.
set +e

region () { # file  anchor-regex  before  after
  local F="$1" A="$2" B="${3:-4}" AF="${4:-40}"
  [ -f "$F" ] || { echo "  (no $F)"; return; }
  local LN; LN=$(grep -nE "$A" "$F" 2>/dev/null | head -1 | cut -d: -f1)
  [ -n "$LN" ] || { echo "  (anchor /$A/ not found in $F)"; return; }
  echo "---- $F   [anchor '$A' @ line $LN] ----"
  sed -n "$((LN>B?LN-B:1)),$((LN+AF))p" "$F"
  echo "···· end ····"
}

echo "################ GSZ  /opt/gsz  (galaxyzayron.store) ################"
cd /opt/gsz 2>/dev/null
echo; echo "===== A) renew_line + renew_of branch (the fallback to a new line) ====="
region routes/checkout.js "_ofR\.renew_line" 3 60
echo; echo "===== B) async renew-status poll handling ====="
region routes/checkout.js "renewStatus\(o\.bot_order_id\)" 8 34
echo; echo "===== C) the drainer / re-processor — what order status gets retried ====="
grep -rnE "setInterval|drainOnce|drain\(|pollOnce|processOrder|status='delivering'|status = 'delivering'|status IN \(|WHERE status" routes/checkout.js lib/*.js server.js 2>/dev/null | grep -ivE "node_modules" | head -30

echo; echo "################ ZAYRON  /opt/zayron  (zayron.tv) ################"
cd /opt/zayron 2>/dev/null
echo; echo "===== A) orderDispatch.js — renew vs submitOrder decision (full, small file) ====="
if [ -f lib/orderDispatch.js ]; then nl -ba lib/orderDispatch.js | sed -n '1,160p'; else echo "  (no lib/orderDispatch.js)"; fi
echo; echo "===== B) orderWorker.js — the renew / fresh-line-only-if-cant-extend logic ====="
region lib/orderWorker.js "renewal|renew|extend|fresh line" 6 45
echo; echo "===== C) renew status poll on zayron ====="
grep -rnE "renewStatus|renew-status|status *=='?(failed|done|pending|working)'?|\.transient|line_not_found|needs_password|panel_unreachable" lib/*.js routes/*.js 2>/dev/null | grep -ivE "node_modules" | head -25
echo "---- lib/gszApi.js renew fns ----"; grep -nE "function renew|renew =|renewStatus|/api/renew" lib/gszApi.js 2>/dev/null
echo; echo "################ END ################"
