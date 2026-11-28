#!/usr/bin/env bash
# diagLibrarySync3 — READ-ONLY. zayron data.js count composer + formatter, gsz fmt(), and a corrected
# side-by-side (zayron shown vs gsz shown). Changes nothing.
set +e
G=/opt/gsz; Z=/opt/zayron

echo "############ A. zayron/lib/data.js — count composer (lines 140-300) ############"
sed -n '140,300p' "$Z/lib/data.js" 2>/dev/null

echo
echo "############ B. zayron formatter (niceNum/niceCount) ############"
grep -n "function niceNum\|niceNum =\|function niceCount\|niceCount =\|function niceNum(" "$Z/lib/data.js" "$Z/routes/admin.js" 2>/dev/null | head
grep -rn "niceNum\s*=\s*function\|const niceNum\|function niceNum" "$Z/lib" 2>/dev/null | head

echo
echo "############ C. gsz product.ejs fmt() + the stat block (255-285, 610-625) ############"
grep -n "function fmt\|fmt=function\|fmt =" "$G/views/product.ejs" 2>/dev/null | head
sed -n '255,285p' "$G/views/product.ejs" 2>/dev/null

echo
echo "############ D. CORRECTED side-by-side (zayron niceNum(raw||count) vs gsz fmt(raw||count)) ############"
( cd "$Z" && NODE_PATH="$Z/node_modules" node -e '
const {Pool}=require("pg");const fs=require("fs");
function parseEnv(p){var env={};try{fs.readFileSync(p,"utf8").split(/\r?\n/).forEach(function(l){var m=l.match(/^([A-Z0-9_]+)\s*=\s*(.*)$/i);if(m)env[m[1]]=m[2].replace(/^["\x27]|["\x27]$/g,"").trim();});}catch(e){}return env;}
const ze=parseEnv("/opt/zayron/.env"), ge=parseEnv("/opt/gsz/.env");
const zp=new Pool({host:ze.DB_HOST||"127.0.0.1",port:Number(ze.DB_PORT||5432),user:ze.DB_USER,password:String(ze.DB_PASS||""),database:ze.DB_NAME});
const gp=new Pool({host:ge.DB_HOST||"127.0.0.1",port:Number(ge.DB_PORT||5432),user:ge.DB_USER,password:String(ge.DB_PASS||""),database:ge.DB_NAME});
const norm=s=>String(s||"").toLowerCase().replace(/[^a-z0-9]/g,"").replace(/iptv|ott|tv/g,"");
(async()=>{try{
 const zs=(await zp.query("SELECT name, slug, channels, movies, series FROM servers ORDER BY name")).rows;
 const gl=(await gp.query("SELECT name, server_key, live_count, vod_count, series_count, raw_live, raw_vod, raw_series FROM iptv_library")).rows;
 const gmap={}; gl.forEach(x=>{const lv=(+x.raw_live>0?+x.raw_live:+x.live_count)||0,vd=(+x.raw_vod>0?+x.raw_vod:+x.vod_count)||0,sr=(+x.raw_series>0?+x.raw_series:+x.series_count)||0,clv=(+x.live_count)||0,cvd=(+x.vod_count)||0,csr=(+x.series_count)||0;gmap[norm(x.name)]={lv,vd,sr,clv,cvd,csr};gmap[norm(x.server_key)]={lv,vd,sr,clv,cvd,csr};});
 console.log("  SERVER                 ZAYRON-NOW(ch/mov/ser)   GSZ-CLEANED(what zayron pulls)  GSZ-SHOWN(raw-pref)       match-now?");
 zs.forEach(z=>{const g=gmap[norm(z.slug)]||gmap[norm(z.name)]||null; const zc=[z.channels,z.movies,z.series].map(v=>String(v==null?"":v)); const cleaned=g?[g.clv,g.cvd,g.csr]:["-","-","-"]; const shown=g?[g.lv,g.vd,g.sr]:["-","-","-"]; const ok=g?((String(z.channels).replace(/\D/g,"")==String(g.lv))?"=":"DIFF"):"NO-MATCH"; console.log("  "+String(z.name||"").padEnd(22).slice(0,22)+" "+(zc.join("/")).padEnd(24)+" "+(cleaned.join("/")).padEnd(30)+" "+(shown.join("/")).padEnd(24)+" "+ok);});
}catch(e){console.log("  ERR",e.message);} await zp.end(); await gp.end();})();' 2>&1 | head -40 )
