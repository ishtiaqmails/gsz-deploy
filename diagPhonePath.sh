#!/usr/bin/env bash
# diagPhonePath.sh — READ-ONLY. Show the phone-agent cred path so we can make it prefer a
# manual source for 403-blocked panels (B1G). Prints the relevant routes/iptv.js endpoint,
# the ingest endpoint, credsource.resolve, and what URLs agent.sh calls. No writes.
set +e
G=/opt/gsz
echo "================ PHONE PATH RECON (read-only) ================"

echo; echo "===== routes/iptv.js — endpoint list ====="
grep -nE "router\.(get|post|put|delete)\(" "$G/routes/iptv.js" 2>/dev/null

echo; echo "===== routes/iptv.js — the cred/m3u_url endpoint (around 'm3u_url: url') ====="
LN=$(grep -nE "m3u_url:\s*url|res\.json\(\{\s*ok:\s*true,\s*source" "$G/routes/iptv.js" 2>/dev/null | head -1 | cut -d: -f1)
[ -n "$LN" ] && sed -n "$((LN>45?LN-45:1)),$((LN+8))p" "$G/routes/iptv.js"

echo; echo "===== routes/iptv.js — ingest endpoint (phone pushes library here) ====="
LN=$(grep -nE "ingest" "$G/routes/iptv.js" 2>/dev/null | head -1 | cut -d: -f1)
[ -n "$LN" ] && sed -n "$((LN>5?LN-5:1)),$((LN+40))p" "$G/routes/iptv.js"

echo; echo "===== credsource.js — resolve() signature + any manual-source awareness ====="
grep -nE "exports|function resolve|resolve\s*[:=]|manual|iptv_manual_sources|panel-sample|forceTrial|allowTrial|m3u_url" "$G/lib/iptv/credsource.js" 2>/dev/null | head -30
LN=$(grep -nE "resolve\s*[:=]|async function resolve|function resolve" "$G/lib/iptv/credsource.js" 2>/dev/null | head -1 | cut -d: -f1)
[ -n "$LN" ] && { echo "-- resolve() head --"; sed -n "${LN},$((LN+30))p" "$G/lib/iptv/credsource.js"; }

echo; echo "===== agent.sh — which server URLs the phone calls ====="
grep -nE "http|curl|wget|API|URL=|ingest|/internal|/library|INGEST|KEY" "$G/lib/iptv/agent.sh" 2>/dev/null | head -30

echo; echo "===== how the phone knows the server base + ingest key (env) ====="
grep -nE "IPTV_INGEST|INGEST_KEY|AGENT|PHONE|BASE_URL|SITE_URL" "$G/.env" 2>/dev/null | sed -E 's/=(.*)/=<set>/'
echo; echo "================ END ================"
