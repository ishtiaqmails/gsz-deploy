#!/usr/bin/env bash
# stepZayronDescTokens — resolve {channels}/{movies}/{series} tokens in zayron.tv descriptions, FAQs and SEO
# AFTER the galaxyzayron library sync, so description text shows the same exact numbers as the cards.
# Moves the existing fillAll() token pass to just before the return (after the sync). Only lib/data.js changes.
# Backup + anchored patch (aborts if anchors absent) + node --check + pm2 restart zayron + health 200 + revert.
set -e
Z=/opt/zayron; cd "$Z"
ZPORT=$(grep -E '^PORT=' .env 2>/dev/null | head -1 | cut -d= -f2 | tr -d ' "'\''' ); ZPORT=${ZPORT:-3500}
TS=$(date +%s); B="$Z/.retired/$TS"; mkdir -p "$B"; cp "$Z/lib/data.js" "$B/data.js"
revert(){ cp "$B/data.js" "$Z/lib/data.js"; pm2 restart zayron >/dev/null 2>&1 || true; }
T="$(mktemp -d)"
cat > "$T/data_tokens_applier.js" <<'APPLY'
'use strict';
const fs = require('fs');
const F = process.argv[2];
let s = fs.readFileSync(F, 'utf8');
function must(c, m) { if (!c) { console.error('ABORT: ' + m); process.exit(5); } }

const BLOCK = "  try {\n    SERVERS.forEach(x => fillAll(x, x.id));\n    PLAYERS.forEach(x => fillAll(x, null));\n    DEVICES.forEach(x => fillAll(x, null));\n  } catch (e) {}";
const BLOCKNL = BLOCK + "\n";
// E1: remove the early fillAll block (runs before the library sync -> tokens use zayron's own numbers)
must(s.split(BLOCKNL).length - 1 === 1, 'fillAll block (with trailing newline) not found exactly once');
s = s.split(BLOCKNL).join("");
// E2: re-insert it immediately before the main return, i.e. AFTER the library sync blocks
const RET = "  return {\n    servers: SERVERS, players: PLAYERS, resellers: RESELLERS,";
must(s.split(RET).length - 1 === 1, 'return anchor not found exactly once');
s = s.split(RET).join("  // tokens resolved AFTER the library sync, so descriptions use galaxyzayron's exact numbers\n" + BLOCK + "\n" + RET);
fs.writeFileSync(F, s);
console.log('data.js PATCHED OK — token resolution now runs after the library sync');
APPLY
node "$T/data_tokens_applier.js" "$Z/lib/data.js" || { echo "patch aborted — reverting"; revert; rm -rf "$T"; exit 1; }
rm -rf "$T"
node --check "$Z/lib/data.js" || { echo "syntax error — reverting"; revert; exit 1; }
pm2 restart zayron >/dev/null 2>&1 || pm2 restart zayron
HC=000
for i in $(seq 1 15); do sleep 1; HC=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${ZPORT}/" 2>/dev/null || echo 000); [ "$HC" = "200" ] && break; done
echo "zayron / http=${HC}"
[ "$HC" = "200" ] || { echo "zayron not serving 200 — reverting"; revert; exit 1; }
echo "DONE: zayron.tv description/FAQ/SEO numbers now match the card counts (galaxyzayron exact). Backup at $B"
