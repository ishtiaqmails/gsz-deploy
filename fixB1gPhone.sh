#!/usr/bin/env bash
# fixB1gPhone.sh "<m3u_url>" — make the phone agent pull B1G from a working manual line.
#  (1) routes/iptv.js: /internal/iptv/url/:sku now PREFERS an active manual m3u source (additive) —
#      panels that 403 the datacenter (B1G) get pulled by the phone over its residential IP.
#  (2) registers B1G's manual source from the URL arg (NEVER stored in this public repo).
#  Backup + anchored atomic patch + node --check + pm2 restart gsz + health 200 + auto-revert.
#  No other panel affected; credsource untouched; the reseller bot is not touched.
set +e
URL="$1"
if [ -z "$URL" ]; then echo 'usage: bash fixB1gPhone.sh "<m3u_url>"'; exit 1; fi
export U="$URL"
G=/opt/gsz; cd "$G"
R="$G/routes/iptv.js"
PORT=$(grep -E '^PORT=' "$G/.env" 2>/dev/null | head -1 | cut -d= -f2 | tr -d ' "'\''')
PORT=${PORT:-3900}
TS=$(date +%s); B="$G/.iptv-fix-bak/$TS"; mkdir -p "$B"; cp "$R" "$B/iptv.js"
revert(){ echo "reverting routes/iptv.js"; cp "$B/iptv.js" "$R"; pm2 restart gsz >/dev/null 2>&1 || true; }
echo "== fixB1gPhone ==  backup: $B"

# ---- (1) patch routes/iptv.js (anchored, atomic, idempotent) ----
node <<'NODE'
const fs=require('fs'); const R='/opt/gsz/routes/iptv.js'; let s=fs.readFileSync(R,'utf8');
if(s.indexOf('iptv_manual_sources ms JOIN products')!==-1){ console.log('routes already patched — skipping code change'); process.exit(0); }
const OLD="      const fresh = req.query.fresh === '1' || req.query.fresh === 'true';";
const n=s.split(OLD).length-1;
if(n!==1){ console.error('ABORT: anchor matched x'+n); process.exit(5); }
const INS=[
"      // Prefer an ACTIVE manual source: panels that 403 the datacenter (e.g. B1G) are pulled by the",
"      // phone over its residential IP. No manual source => unchanged credsource behaviour below.",
"      try {",
"        const _ms = (await pool.query(\"SELECT ms.m3u_url FROM iptv_manual_sources ms JOIN products p ON p.slug = ms.server_key JOIN product_plans pp ON pp.product_id = p.id WHERE pp.bot_sku = $1 AND ms.active AND ms.kind = 'm3u' AND ms.m3u_url IS NOT NULL LIMIT 1\", [req.params.sku])).rows[0];",
"        if (_ms && _ms.m3u_url) return res.json({ ok: true, source: 'manual', m3u_url: _ms.m3u_url, dns: null });",
"      } catch (_e) {}",
OLD].join('\n');
s=s.split(OLD).join(INS);
fs.writeFileSync(R,s);
console.log('routes/iptv.js patched');
NODE
[ $? -eq 0 ] || { echo "patch step failed"; revert; rm -rf "$B"; exit 1; }
node --check "$R" || { echo "syntax error after patch"; revert; exit 1; }
grep -q 'iptv_manual_sources ms JOIN products' "$R" || { echo "patch not present"; revert; exit 1; }

# ---- (2) register B1G manual source (url is a runtime arg) ----
node <<'NODE'
(async()=>{ const G='/opt/gsz', url=process.env.U, SLUG='b1g-tv-iptv', NAME='B1G TV IPTV';
 try{require(G+'/node_modules/dotenv').config({path:G+'/.env'});}catch(e){}
 const {Pool}=require(G+'/node_modules/pg'); const E=process.env;
 const pool=new Pool({host:E.DB_HOST||'127.0.0.1',port:+(E.DB_PORT||5432),user:E.DB_USER,password:String(E.DB_PASS||''),database:E.DB_NAME,max:2});
 await pool.query("INSERT INTO iptv_manual_sources(server_key,name,kind,m3u_url,host,username,password,active) VALUES($1,$2,'m3u',$3,null,null,null,true) ON CONFLICT (server_key) DO UPDATE SET name=$2,kind='m3u',m3u_url=$3,active=true",[SLUG,NAME,url]);
 console.log('B1G manual source registered');
 await pool.end();
})().catch(e=>{console.log('register error:',e.message);process.exit(7);});
NODE
[ $? -eq 0 ] || { echo "register failed"; revert; exit 1; }

# ---- restart + health ----
pm2 restart gsz >/dev/null 2>&1 || pm2 restart gsz
HC=000; for i in $(seq 1 15); do sleep 1; HC=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${PORT}/" 2>/dev/null || echo 000); [ "$HC" = "200" ] && break; done
echo "gsz / http=${HC}"
[ "$HC" = "200" ] || { echo "site not serving 200"; revert; exit 1; }

# ---- verify the phone cred endpoint now hands B1G the manual line ----
KEY=$(grep -E '^IPTV_INGEST_KEY=' "$G/.env" 2>/dev/null | head -1 | cut -d= -f2- | tr -d ' "'\''')
echo "-- GET /internal/iptv/url/SKU-00036 now returns (creds redacted) --"
curl -s "http://127.0.0.1:${PORT}/internal/iptv/url/SKU-00036?key=${KEY}" | sed -E 's/(password=)[^&"]*/\1***/g; s/(username=)[^&"]*/\1***/g' | head -c 320; echo
echo
echo "DONE — code patched + B1G manual source registered. Backup at $B"
echo "NEXT: trigger your POCO phone agent so it pulls the full line now (Termux):"
echo "      nohup sh ~/gsz-run.sh >/dev/null 2>&1 &"
echo "      (otherwise it runs on its own 12h sweep.)  After it pushes, B1G Live populates on both sites."
echo "To undo code:  cp $B/iptv.js $R && pm2 restart gsz"
