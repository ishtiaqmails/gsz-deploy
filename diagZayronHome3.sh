#!/usr/bin/env bash
# diagZayronHome3 — READ-ONLY. Verifies: (A) what fields data.js sends per server (is 'tags' present?),
# (B) which footer/nav links actually have routes/pages, (D) whether the hidden #hfind block is used.
set +e
Z=/opt/zayron; H="$Z/views/site-template.html"

echo "############ A. data.js SERVERS map — fields sent to the page (does it include tags?) ############"
sed -n '27,60p' "$Z/lib/data.js" 2>/dev/null

echo
echo "############ B. Route coverage for footer/nav links ############"
echo "-- all GET/use routes registered across zayron routes --"
grep -rhoE "router\.(get|post|use)\(['\"]/[A-Za-z0-9_:+-]*" "$Z/routes" 2>/dev/null | sed -E "s/router\.(get|post|use)\(['\"]//" | sort -u | head -80
echo
echo "-- server.js / app mounts (app.use) --"
grep -rhnE "app\.use\(['\"]/|require\('\./routes" "$Z/server.js" "$Z/app.js" "$Z/index.js" 2>/dev/null | head -40
echo
echo "-- quick check: do these paths 404? (curl localhost) --"
ZPORT=$(grep -E '^PORT=' "$Z/.env" 2>/dev/null | head -1 | cut -d= -f2 | tr -d ' "'\''' ); ZPORT=${ZPORT:-3500}
for p in /about /contact /reviews /write-review /blog /buy-safe /refunds /shipping /privacy /sitemap /iptv /best-iptv /iptv-free-trial /compare /resellers /iptv-support /find /download; do
  code=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${ZPORT}${p}" 2>/dev/null || echo ERR)
  echo "  ${code}  ${p}"
done

echo
echo "############ D. Is the hidden #hfind block populated anywhere? ############"
grep -n "hfind\|hfAll\|hfLive\|hfMov\|hfSer" "$H" 2>/dev/null | head
