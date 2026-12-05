#!/usr/bin/env bash
# diagZayronRenewWorker.sh — READ-ONLY. Dump zayron.tv's orderWorker renew decision + the
# fallback that makes a fresh line, so the same reason/transient rule can be applied there. No writes.
set +e
cd /opt/zayron 2>/dev/null || { echo "no /opt/zayron"; exit 0; }
echo "===== orderWorker.js — renew decision + fallback (lines 40-170) ====="
nl -ba lib/orderWorker.js 2>/dev/null | sed -n '40,170p'
echo
echo "===== where renewLine / pollRenew / submit / new-line are invoked ====="
grep -nE "renewLine|pollRenew|dispatch\.submit|\.submit\(|renew_of|renew_username|fresh line|new line|createLine|status *=|not_found|transient|needs_password|panel_unreachable" lib/orderWorker.js 2>/dev/null | head -40
echo "================ END ================"
