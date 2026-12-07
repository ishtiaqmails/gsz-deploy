#!/usr/bin/env bash
# diagZayronEditorBuild.sh — READ-ONLY. Map the exact spots for the zayron server-editor rebuild:
#  1) server_plans + servers columns (need plan_key + an adult flag)
#  2) the full server SAVE handler (fields read + how server_plans is written)
#  3) where the WEBSITE renders ribbon/flag, tags, accent colour (card + product page) — to remove flag/tags
# No writes.
set +e
cd /opt/zayron 2>/dev/null || { echo "no /opt/zayron"; exit 0; }

echo "===== 1) columns: server_plans + servers ====="
cat > /tmp/_cols.js <<'NODE'
(async()=>{const Z='/opt/zayron';try{require(Z+'/node_modules/dotenv').config({path:Z+'/.env'});}catch(e){}
const {Pool}=require(Z+'/node_modules/pg');const E=process.env;
const pool=new Pool({host:E.DB_HOST||'127.0.0.1',port:+(E.DB_PORT||5432),user:E.DB_USER,password:String(E.DB_PASS||''),database:E.DB_NAME});
for(const t of ['server_plans','servers']){try{const r=await pool.query("SELECT column_name,data_type FROM information_schema.columns WHERE table_schema='public' AND table_name=$1 ORDER BY ordinal_position",[t]);console.log('\n'+t+' ('+r.rows.length+' cols): '+r.rows.map(x=>x.column_name).join(', '));}catch(e){console.log(t,'err',e.message);}}
await pool.end();})();
NODE
node /tmp/_cols.js; rm -f /tmp/_cols.js

echo; echo "===== 2) full server SAVE handler (POST /servers/:id) ====="
LN=$(grep -nE "router\.post\('/servers/:id'" routes/admin.js 2>/dev/null | head -1 | cut -d: -f1)
[ -n "$LN" ] && sed -n "${LN},$((LN+74))p" routes/admin.js

echo; echo "===== 3) where the WEBSITE shows flag / tags / accent colour ====="
echo "-- server.js hits --"
grep -nE "\.flag|\.tags|\.color|ribbon|--accent|accent" server.js 2>/dev/null | grep -ivE "node_modules" | head -30
echo "-- other files mentioning flag/tags/color (templates etc) --"
grep -rlnE "s\.flag|\.tags|server.*color|--accent|ribbon" *.js *.html views 2>/dev/null | grep -ivE "node_modules|routes/admin.js" | head
echo "-- card builder context (flag/tags/color) --"
for pat in "flag" "tags" "color"; do echo "  ~ $pat ~"; grep -nE "$pat" server.js 2>/dev/null | grep -ivE "node_modules|flagemoji|colorscheme" | head -8; done
echo "================ END ================"
