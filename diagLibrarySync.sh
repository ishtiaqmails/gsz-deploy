#!/usr/bin/env bash
# diagLibrarySync — READ-ONLY. Finds why zayron.tv IPTV cards show different Live/Movies/Series counts
# than galaxyzayron.store. Maps each site's source + refresh, and prints them side by side. Changes nothing.
set +e
G=/opt/gsz; Z=/opt/zayron

echo "############ 1. GSZ — where product cards get IPTV counts ############"
grep -rln "live_count\|raw_live\|iptv_library\|vod_count\|series_count" "$G/lib" "$G/routes" "$G/views" 2>/dev/null | grep -vE 'node_modules|\.retired|\.bak' | head
echo "-- storefront.js count expressions:"
grep -n "live_count\|raw_live\|iptv_library\|vod_count\|series_count" "$G/lib/storefront.js" 2>/dev/null | head -20
echo "-- product-card view (the number the customer sees):"
grep -rn "Live\|Movies\|Series\|live_count\|raw_live\|channels" "$G/views" 2>/dev/null | grep -vE 'node_modules|admin/' | head -15

echo
echo "############ 2. GSZ — iptv_library rows (authoritative counts) ############"
( cd "$G" && NODE_PATH="$G/node_modules" node -e '
const {Pool}=require("pg");require("dotenv").config();
const p=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,database:process.env.DB_NAME,user:process.env.DB_USER,password:process.env.DB_PASS});
(async()=>{try{
 const r=(await p.query("SELECT pr.name, pr.slug, l.server_key, l.live_count, l.vod_count, l.series_count, l.raw_live, l.raw_vod, l.raw_series, to_char(l.updated_at,\x27MM-DD HH24:MI\x27) u FROM products pr JOIN categories c ON c.id=pr.category_id LEFT JOIN iptv_library l ON l.server_key=pr.slug WHERE c.slug=\x27iptv\x27 AND pr.active AND NOT pr.hidden ORDER BY pr.name")).rows;
 r.forEach(x=>{var lv=(+x.raw_live>0?x.raw_live:x.live_count)||0,vd=(+x.raw_vod>0?x.raw_vod:x.vod_count)||0,sr=(+x.raw_series>0?x.raw_series:x.series_count)||0;console.log("  "+(x.name||"").padEnd(22).slice(0,22)+" key="+(x.server_key||"-").padEnd(14)+" LIVE="+String(lv).padStart(6)+" VOD="+String(vd).padStart(7)+" SER="+String(sr).padStart(6)+"  @"+(x.u||"never"));});
}catch(e){console.log("  ERR",e.message);} await p.end();})();' 2>&1 | head -40 )

echo
echo "############ 3. ZAYRON — where its cards get counts (source files) ############"
grep -rln "live_count\|raw_live\|iptv_library\|vod_count\|series_count\|channels\|movies\|series" "$Z/lib" "$Z/routes" "$Z/views" 2>/dev/null | grep -vE 'node_modules|\.retired|\.bak' | head
echo "-- zayron count expressions in code:"
grep -rn "live_count\|raw_live\|iptv_library\|vod_count\|series_count" "$Z/lib" "$Z/routes" 2>/dev/null | grep -vE 'node_modules|\.retired' | head -20

echo
echo "############ 4. ZAYRON — DB tables/columns that look like a library ############"
( cd "$Z" && NODE_PATH="$Z/node_modules" node -e '
const {Pool}=require("pg");require("dotenv").config();
const p=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,database:process.env.DB_NAME,user:process.env.DB_USER,password:process.env.DB_PASS});
(async()=>{try{
 const t=(await p.query("SELECT table_name FROM information_schema.tables WHERE table_schema=\x27public\x27 AND (table_name ILIKE \x27%librar%\x27 OR table_name ILIKE \x27%iptv%\x27 OR table_name ILIKE \x27%channel%\x27 OR table_name ILIKE \x27%count%\x27) ORDER BY table_name")).rows;
 console.log("  library-ish tables: "+(t.map(x=>x.table_name).join(", ")||"(none)"));
 const cols=(await p.query("SELECT table_name,column_name FROM information_schema.columns WHERE table_schema=\x27public\x27 AND (column_name ILIKE \x27%live%\x27 OR column_name ILIKE \x27%vod%\x27 OR column_name ILIKE \x27%series%\x27 OR column_name ILIKE \x27%movie%\x27 OR column_name ILIKE \x27%channel%\x27) ORDER BY table_name,column_name")).rows;
 console.log("  count-ish columns:"); cols.forEach(x=>console.log("    "+x.table_name+"."+x.column_name));
}catch(e){console.log("  ERR",e.message);} await p.end();})();' 2>&1 | head -40 )

echo
echo "############ 5. ZAYRON — its IPTV products + the counts it shows ############"
( cd "$Z" && NODE_PATH="$Z/node_modules" node -e '
const {Pool}=require("pg");require("dotenv").config();
const p=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,database:process.env.DB_NAME,user:process.env.DB_USER,password:process.env.DB_PASS});
(async()=>{try{
 const prods=(await p.query("SELECT table_name FROM information_schema.tables WHERE table_schema=\x27public\x27 AND table_name=\x27products\x27")).rows;
 if(!prods.length){console.log("  no products table"); await p.end(); return;}
 const cols=(await p.query("SELECT column_name FROM information_schema.columns WHERE table_name=\x27products\x27")).rows.map(x=>x.column_name);
 console.log("  products columns: "+cols.join(", "));
}catch(e){console.log("  ERR",e.message);} await p.end();})();' 2>&1 | head -20 )

echo
echo "############ 6. Refresh engines + cron (both sites) ############"
echo "-- pm2 processes:"; pm2 jlist 2>/dev/null | node -e 'let d="";process.stdin.on("data",c=>d+=c).on("end",()=>{try{JSON.parse(d).forEach(x=>console.log("  "+x.name+" ["+x.pm2_env.status+"]"));}catch(e){console.log("  (pm2 parse err)")}})' 2>/dev/null
echo "-- gsz library pull/refresh code:"; grep -rln "iptv_refresh\|refreshLibrary\|iptv_library\|pullLibrary\|fetchLibrary\|library" "$G/lib" "$G/routes" 2>/dev/null | grep -vE 'node_modules|\.retired' | head
echo "-- zayron library pull/refresh code:"; grep -rln "iptv_refresh\|refreshLibrary\|pullLibrary\|fetchLibrary\|library\|lineup" "$Z/lib" "$Z/routes" 2>/dev/null | grep -vE 'node_modules|\.retired' | head
echo "-- crontab:"; crontab -l 2>/dev/null | grep -iv '^#' | grep -i 'library\|iptv\|refresh\|zayron\|gsz' | head
