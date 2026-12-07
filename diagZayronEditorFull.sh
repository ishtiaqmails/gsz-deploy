#!/usr/bin/env bash
# diagZayronEditorFull.sh — READ-ONLY. The exact current server add/edit FORM builder + SAVE handler
# in zayron routes/admin.js, with real line numbers — the source needed to rebuild the editor cleanly. No writes.
set +e
cd /opt/zayron 2>/dev/null || { echo "no /opt/zayron"; exit 0; }
A=$(grep -nE "let s = \{ id: 'new'" routes/admin.js | head -1 | cut -d: -f1)
E=$(grep -nE "router\.post\('/servers/:id/delete'" routes/admin.js | head -1 | cut -d: -f1)
[ -z "$A" ] && { echo "form-builder start not found"; exit 0; }
[ -z "$E" ] && E=$((A+330))
echo "===== routes/admin.js  lines $((A>8?A-8:1))..$((E-1))  (form builder + save handler) ====="
awk -v s=$((A>8?A-8:1)) -v e=$((E-1)) 'NR>=s&&NR<=e{printf "%d\t%s\n",NR,$0}' routes/admin.js
echo "================ END ================"
