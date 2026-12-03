#!/usr/bin/env bash
# diagGoldenCard.sh — READ-ONLY. Golden OTT live count is CORRECT in the library but NOT
# showing on the product card. Find exactly how the card resolves its count and where Golden
# falls out of that mapping. No writes. No pulls. No credits.
set +e
G=/opt/gsz; cd "$G"
echo "================ GOLDEN OTT CARD-COUNT RECON (read-only) ================"

echo; echo "===== 1) Golden product + plans (slug / bot_sku / server_key the card would key on) ====="
cat > /tmp/_gc.js <<'NODE'
(async()=>{ const G='/opt/gsz';
 try{require(G+'/node_modules/dotenv').config({path:G+'/.env'});}catch(e){}
 const {Pool}=require(G+'/node_modules/pg'); const E=process.env;
 const pool=new Pool({host:E.DB_HOST||'127.0.0.1',port:+(E.DB_PORT||5432),user:E.DB_USER,password:String(E.DB_PASS||''),database:E.DB_NAME});
 const show=async(t,q,a)=>{try{const r=await pool.query(q,a||[]);console.log('\n-- '+t+' ('+r.rows.length+') --');r.rows.forEach(x=>console.log('   '+JSON.stringify(x)));}catch(e){console.log('   ['+t+'] '+e.message);}};
 // product row
 await show('product(s) matching golden',
   "SELECT id,slug,name,category,COALESCE(live_count,-1) AS prod_live_count FROM products WHERE name ILIKE '%golden%' OR slug ILIKE '%golden%'");
 // plans
 await show('plans for golden',
   "SELECT pp.product_id, p.slug, pp.bot_sku, pp.plan_key, pp.label FROM product_plans pp JOIN products p ON p.id=pp.product_id WHERE p.name ILIKE '%golden%' OR p.slug ILIKE '%golden%' ORDER BY pp.product_id");
 // library rows — does golden have one, and under what server_key?
 await show('iptv_library rows (all servers, key counts)',
   "SELECT server_key, COALESCE(raw_live,-1) AS raw_live, COALESCE(live_count,-1) AS live_count, COALESCE(updated_at,'1970-01-01') AS updated FROM iptv_library ORDER BY server_key");
 // manual sources (server_key mapping)
 await show('iptv_manual_sources (server_key -> product slug map)',
   "SELECT server_key, kind, active, left(COALESCE(m3u_url,''),40) AS m3u_head FROM iptv_manual_sources ORDER BY server_key");
 await pool.end();
})();
NODE
node /tmp/_gc.js; rm -f /tmp/_gc.js

echo; echo "===== 2) How the product CARD gets its live count (template + route) ====="
echo "-- grep the count field used on cards --"
grep -rnE "live_count|raw_live|liveCount|live_channels|Live Channels|channels_count|chCount|\.live\b" views routes lib 2>/dev/null | grep -ivE "node_modules" | head -40

echo; echo "===== 3) The exact lookup that attaches a count to each product (the mapping join) ====="
grep -rnE "iptv_library|gszLibrary|library/|summary\.json|server_key|libFor|countFor|shown\(" routes lib views 2>/dev/null | grep -ivE "node_modules" | head -40

echo; echo "===== 4) Compare a WORKING panel vs golden — which key does the card match on? ====="
echo "-- the product->library key resolver (slug? bot_sku? server_key?) --"
F=$(grep -rlnE "iptv_library|server_key" routes lib 2>/dev/null | grep -ivE "node_modules" | head -1)
echo "resolver file: $F"
[ -n "$F" ] && { LN=$(grep -nE "server_key|iptv_library" "$F" | head -1 | cut -d: -f1); [ -n "$LN" ] && sed -n "$((LN>6?LN-6:1)),$((LN+30))p" "$F"; }

echo; echo "===== 5) IPTV category detection — is golden even treated as an IPTV product for the count? ====="
grep -rnE "category *=* *'iptv'|is_iptv|iptvProducts|category.*iptv|ILIKE '%iptv%'" routes lib views 2>/dev/null | grep -ivE "node_modules" | head -20

echo; echo "================ END ================"
