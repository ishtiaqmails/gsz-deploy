#!/usr/bin/env bash
# diagZayronSync.sh — READ-ONLY. How does zayron.tv get IPTV library counts from galaxyzayron,
# and where is it cached (so B1G live still reads 0 on zayron while gsz shows 18370)? No writes.
set +e
Z=/opt/zayron
echo "================ ZAYRON LIBRARY SYNC RECON (read-only) ================"
echo "utc=$(date -u)"

echo; echo "===== lib/ files that look like the gsz/library bridge ====="
ls -la "$Z/lib" 2>/dev/null | grep -iE 'gsz|librar|iptv|api|sync|cache'

echo; echo "===== gszLibrary.js — fetch target, raw-vs-clean, cache TTL ====="
for f in "$Z/lib/gszLibrary.js" "$Z/lib/gszApi.js"; do
  [ -f "$f" ] || continue
  echo "----- $f -----"
  grep -nE "summary\.json|/iptv/|fetch|http|TTL|cache|ttl|raw_live|live_count|setTimeout|Date\.now|maxAge|3600|6000?0|require" "$f" 2>/dev/null | head -40
done

echo; echo "===== data.js — the LIBRARY SYNC block (how counts land on SERVERS) ====="
LN=$(grep -nE "LIBRARY SYNC|gszLibrary|summary|live_count|raw_live|\.ch\b|liveCount" "$Z/lib/data.js" 2>/dev/null | head -1 | cut -d: -f1)
grep -nE "LIBRARY SYNC|gszLibrary|getLibrary|summary|live_count|raw_live|liveCount|\.ch =|ch:|vod:|series:" "$Z/lib/data.js" 2>/dev/null | head -30
[ -n "$LN" ] && { echo "-- context around first hit (line $LN) --"; sed -n "$((LN>6?LN-6:1)),$((LN+30))p" "$Z/lib/data.js"; }

echo; echo "===== any cache file / interval / cron for the sync ====="
grep -rnE "setInterval|cron|gszLibrary|library.*cache|iptv.*cache" "$Z/lib" "$Z/server.js" "$Z/app.js" 2>/dev/null | grep -viE 'node_modules' | head -20
find "$Z" -maxdepth 3 -type f \( -iname '*cache*' -o -iname '*library*json*' \) 2>/dev/null | grep -viE 'node_modules' | head -10
echo; echo "===== zayron PM2 processes ====="
pm2 list 2>/dev/null | grep -iE 'zayron|gsz|iptv' | head
echo; echo "================ END ================"
