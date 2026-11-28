#!/usr/bin/env bash
# diagLibrarySync4 — READ-ONLY. niceNum() body + working side-by-side (zayron via its own dotenv, gsz via
# gszLibrary's proven /opt/gsz/.env parser). Changes nothing.
set +e
Z=/opt/zayron
echo "############ A. zayron niceNum() body (data.js 118-140) ############"
sed -n '118,140p' "$Z/lib/data.js" 2>/dev/null

echo
echo "############ B. SIDE BY SIDE — zayron stored vs what each site WOULD show ############"
( cd "$Z" && NODE_PATH="$Z/node_modules" node -e '
require("dotenv").config();              // zayron DB from its own env (proven)
const {Pool}=require("pg");const fs=require("fs");
const zp=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,user:process.env.DB_USER,password:process.env.DB_PASS,database:process.env.DB_NAME});
// gsz pool via gszLibrary s exact parser
let genv={}; try{ fs.readFileSync("/opt/gsz/.env","utf8").split(/\r?\n/).forEach(function(l){var m=l.match(/^([A-Z0-9_]+)\s*=\s*(.*)$/i);if(m)genv[m[1]]=m[2].replace(/^["\x27]|["\x27]$/g,"").trim();}); }catch(e){}
const gp=new Pool({host:genv.DB_HOST||"127.0.0.1",port:Number(genv.DB_PORT||5432),user:genv.DB_USER,password:genv.DB_PASS,database:genv.DB_NAME});
const norm=s=>String(s||"").toLowerCase().replace(/[^a-z0-9]/g,"").replace(/iptv|ott|tv/g,"");
const loc=n=>Number(n||0).toLocaleString("en-US");
(async()=>{try{
 const zs=(await zp.query("SELECT name, slug, channels, movies, series FROM servers ORDER BY name")).rows;
 const gl=(await gp.query("SELECT name, server_key, live_count, vod_count, series_count, raw_live, raw_vod, raw_series FROM iptv_library")).rows;
 const gmap={}; gl.forEach(x=>{const lv=(+x.raw_live>0?+x.raw_live:+x.live_count)||0,vd=(+x.raw_vod>0?+x.raw_vod:+x.vod_count)||0,sr=(+x.raw_series>0?+x.raw_series:+x.series_count)||0,clv=(+x.live_count)||0;gmap[norm(x.name)]={lv,vd,sr,clv};gmap[norm(x.server_key)]={lv,vd,sr,clv};});
 console.log("  SERVER                 ZAYRON-NOW(ch)   PULLS-NOW(clean live)   SHOULD(raw live)   GSZ-SHOWN");
 let miss=0;
 zs.forEach(z=>{const g=gmap[norm(z.slug)]||gmap[norm(z.name)]||null; if(!g){miss++;} console.log("  "+String(z.name||"").padEnd(22).slice(0,22)+" "+String(z.channels==null?"-":z.channels).padEnd(15)+" "+String(g?g.clv:"NO-MATCH").padEnd(23)+" "+String(g?g.lv:"-").padEnd(18)+" "+(g?loc(g.lv):"-"));});
 console.log("\n  servers with NO gsz match: "+miss+" / "+zs.length);
}catch(e){console.log("  ERR",e.message);} await zp.end(); await gp.end();})();' 2>&1 | head -40 )
