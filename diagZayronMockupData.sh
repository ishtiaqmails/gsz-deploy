#!/usr/bin/env bash
# diagZayronMockupData — READ-ONLY. Grabs Zayron brand tokens (colors/fonts) + real content (servers,
# players, reviews, settings) so the home-page mockup uses the real theme and real data. Changes nothing.
set +e
Z=/opt/zayron; H="$Z/views/site-template.html"

echo "############ A. BRAND tokens — :root colors + fonts ############"
grep -nE ":root\s*\{|--[a-z-]+:\s*#|--[a-z-]+:\s*rgb|font-family:|@font-face|fonts\.googleapis|--disp|--ink|--muted|--line|--card|--bg|--accent|--brand" "$H" 2>/dev/null | head -40
echo "-- google fonts <link> / preconnect --"
grep -nE "googleapis|gstatic|<link[^>]*font" "$H" 2>/dev/null | head

echo
echo "############ B. SERVERS — real data for cards ############"
( cd "$Z" && NODE_PATH="$Z/node_modules" node -e '
require("dotenv").config();const {Pool}=require("pg");
const p=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,user:process.env.DB_USER,password:process.env.DB_PASS,database:process.env.DB_NAME});
(async()=>{try{
 const s=(await p.query("SELECT id,name,slug,color,flag,trial,channels,movies,series,rating,reviews,status,tags,description FROM servers ORDER BY sort,id")).rows;
 for(const x of s){ const pl=(await p.query("SELECT label,price,price_usd FROM plans WHERE server_id=$1 ORDER BY price ASC NULLS LAST, id LIMIT 1",[x.id])).rows[0]||{};
   console.log(JSON.stringify({n:x.name,slug:x.slug,c:x.color,flag:x.flag,trial:x.trial,ch:x.channels,vod:x.movies,ser:x.series,rating:x.rating,reviews:x.reviews,status:x.status,tags:x.tags,desc:(x.description||"").slice(0,70),from:pl.price,from_usd:pl.price_usd,plan:pl.label})); }
}catch(e){console.log("ERR",e.message);} await p.end();})();' 2>&1 | head -30 )

echo
echo "############ C. PLAYERS — real data ############"
( cd "$Z" && NODE_PATH="$Z/node_modules" node -e '
require("dotenv").config();const {Pool}=require("pg");
const p=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,user:process.env.DB_USER,password:process.env.DB_PASS,database:process.env.DB_NAME});
(async()=>{try{
 const cols=(await p.query("SELECT column_name FROM information_schema.columns WHERE table_name=\x27players\x27")).rows.map(x=>x.column_name);
 console.log("players cols: "+cols.join(", "));
 const r=(await p.query("SELECT name, slug, price, description FROM players ORDER BY sort,id LIMIT 20")).rows;
 r.forEach(x=>console.log("  "+JSON.stringify({n:x.name,slug:x.slug,price:x.price,desc:(x.description||"").slice(0,60)})));
}catch(e){console.log("ERR",e.message);} await p.end();})();' 2>&1 | head -30 )

echo
echo "############ D. REVIEWS — 6 real samples ############"
( cd "$Z" && NODE_PATH="$Z/node_modules" node -e '
require("dotenv").config();const {Pool}=require("pg");
const p=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,user:process.env.DB_USER,password:process.env.DB_PASS,database:process.env.DB_NAME});
(async()=>{try{
 const cols=(await p.query("SELECT column_name FROM information_schema.columns WHERE table_name=\x27reviews\x27")).rows.map(x=>x.column_name);
 console.log("reviews cols: "+cols.join(", "));
 const r=(await p.query("SELECT * FROM reviews ORDER BY id DESC LIMIT 6")).rows;
 r.forEach(x=>console.log("  "+JSON.stringify({name:x.name||x.author,rating:x.rating,body:(x.body||x.text||"").slice(0,90),loc:x.location||x.country})));
}catch(e){console.log("ERR",e.message);} await p.end();})();' 2>&1 | head -20 )

echo
echo "############ E. SETTINGS — hero + whatsapp + currency ############"
( cd "$Z" && NODE_PATH="$Z/node_modules" node -e '
require("dotenv").config();const {Pool}=require("pg");
const p=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,user:process.env.DB_USER,password:process.env.DB_PASS,database:process.env.DB_NAME});
(async()=>{try{
 const r=(await p.query("SELECT key,value FROM settings WHERE key IN (\x27whatsapp_number\x27,\x27hero_headline\x27,\x27hero_highlight\x27,\x27hero_sub\x27,\x27currency\x27,\x27site_name\x27)")).rows;
 r.forEach(x=>console.log("  "+x.key+" = "+(x.value||"").slice(0,80)));
}catch(e){console.log("ERR",e.message);} await p.end();})();' 2>&1 | head -20 )
