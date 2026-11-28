#!/usr/bin/env bash
# diagLibrarySync2 — READ-ONLY. Full zayron library path: the cross-DB reader, how servers.channels/movies/series
# get written, where cards read them, and a side-by-side of zayron counts vs gsz's SHOWN counts. Changes nothing.
set +e
G=/opt/gsz; Z=/opt/zayron

echo "############ A. zayron/lib/gszLibrary.js (full) ############"
cat "$Z/lib/gszLibrary.js" 2>/dev/null

echo
echo "############ B. Where servers.channels/movies/series are WRITTEN ############"
grep -rn "channels\s*=\|movies\s*=\|series\s*=\|SET channels\|UPDATE servers\|gszLibrary\|\.live\b\|\.vod\b\|\.series\b" "$Z/lib" "$Z/routes" 2>/dev/null | grep -vE 'node_modules|\.retired|\.bak' | grep -iE 'server|channel|movie|series|gszlib|library|update' | head -30

echo
echo "############ C. Where cards READ channels/movies/series (render) ############"
grep -rn "channels\|movies\|series" "$Z/views/site-template.html" 2>/dev/null | head -15
grep -rn "channels\|movies\|series" "$Z/lib/channels.js" "$Z/lib/data.js" 2>/dev/null | grep -vE 'node_modules' | head -20

echo
echo "############ D. SIDE BY SIDE: zayron servers.* vs gsz SHOWN (raw||count) ############"
( cd "$Z" && NODE_PATH="$Z/node_modules" node -e '
const {Pool}=require("pg");
const fs=require("fs");
function envFile(p){const o={};try{fs.readFileSync(p,"utf8").split(/\r?\n/).forEach(l=>{const m=l.match(/^\s*([A-Z0-9_]+)\s*=\s*(.*)\s*$/);if(m)o[m[1]]=m[2].replace(/^["\x27]|["\x27]$/g,"");});}catch(e){}return o;}
const ze=envFile("/opt/zayron/.env"), ge=envFile("/opt/gsz/.env");
const zp=new Pool({host:ze.DB_HOST,port:ze.DB_PORT,database:ze.DB_NAME,user:ze.DB_USER,password:ze.DB_PASS});
const gp=new Pool({host:ge.DB_HOST,port:ge.DB_PORT,database:ge.DB_NAME,user:ge.DB_USER,password:ge.DB_PASS});
const norm=s=>String(s||"").toLowerCase().replace(/iptv|ott|tv|\s|[^a-z0-9]/g,"");
(async()=>{try{
 const zs=(await zp.query("SELECT name, channels, movies, series FROM servers ORDER BY name")).rows;
 const gl=(await gp.query("SELECT name, server_key, live_count, vod_count, series_count, raw_live, raw_vod, raw_series FROM iptv_library")).rows;
 const gmap={}; gl.forEach(x=>{const lv=(+x.raw_live>0?+x.raw_live:+x.live_count)||0,vd=(+x.raw_vod>0?+x.raw_vod:+x.vod_count)||0,sr=(+x.raw_series>0?+x.raw_series:+x.series_count)||0; gmap[norm(x.name)]={lv,vd,sr,key:x.server_key}; gmap[norm(x.server_key)]={lv,vd,sr,key:x.server_key};});
 console.log("  SERVER                 ZAYRON(ch/mov/ser)            GSZ-SHOWN(live/mov/ser)        match?");
 zs.forEach(z=>{const g=gmap[norm(z.name)]||null; const zc=[z.channels,z.movies,z.series].map(n=>Number(n)||0); const gc=g?[g.lv,g.vd,g.sr]:["-","-","-"]; const ok=g?((zc[0]==g.lv&&zc[1]==g.vd&&zc[2]==g.sr)?"YES":"DIFF"):"NO-MATCH"; console.log("  "+String(z.name||"").padEnd(22).slice(0,22)+" "+(zc.join("/")).padEnd(28)+" "+(gc.join("/")).padEnd(28)+" "+ok);});
}catch(e){console.log("  ERR",e.message);} await zp.end(); await gp.end();})();' 2>&1 | head -40 )

echo
echo "############ E. How the zayron sync is triggered (job/interval/call sites) ############"
grep -rn "gszLibrary\|require('./gszLibrary')\|require(\"./gszLibrary\")" "$Z" 2>/dev/null | grep -vE 'node_modules|\.retired' | head
echo "-- setInterval / schedule near library in zayron:"
grep -rn "setInterval\|cron\|schedule\|refresh" "$Z/lib/gszLibrary.js" "$Z/lib/channels.js" "$Z/lib/data.js" "$Z/index.js" "$Z/server.js" "$Z/app.js" 2>/dev/null | grep -vE 'node_modules' | head -15
echo "-- zayron servers columns:"
( cd "$Z" && NODE_PATH="$Z/node_modules" node -e 'const {Pool}=require("pg");require("dotenv").config();const p=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,database:process.env.DB_NAME,user:process.env.DB_USER,password:process.env.DB_PASS});p.query("SELECT column_name FROM information_schema.columns WHERE table_name=\x27servers\x27 ORDER BY ordinal_position").then(r=>{console.log("  "+r.rows.map(x=>x.column_name).join(", "));return p.end();}).catch(e=>{console.log("  ERR",e.message);process.exit(0);});' 2>&1 | head )
