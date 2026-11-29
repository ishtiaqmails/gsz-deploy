#!/usr/bin/env bash
# diagZayronPrices — READ-ONLY. Finds the server-plan/price table, dumps per-server colour/flag + cheapest price.
set +e
Z=/opt/zayron
( cd "$Z" && NODE_PATH="$Z/node_modules" node -e '
require("dotenv").config();const {Pool}=require("pg");
const p=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,user:process.env.DB_USER,password:process.env.DB_PASS,database:process.env.DB_NAME});
(async()=>{try{
 const t=(await p.query("SELECT table_name FROM information_schema.tables WHERE table_schema=\x27public\x27 AND (table_name ILIKE \x27%plan%\x27 OR table_name ILIKE \x27%price%\x27 OR table_name ILIKE \x27%tier%\x27) ORDER BY table_name")).rows.map(x=>x.table_name);
 console.log("plan/price tables: "+t.join(", "));
 // find a table with server_id + a price-ish column
 let chosen=null, pcol=null;
 for(const tb of t){
   const cols=(await p.query("SELECT column_name FROM information_schema.columns WHERE table_name=$1",[tb])).rows.map(x=>x.column_name);
   if(cols.includes("server_id")){ const pc=cols.find(c=>/price|amount|pkr/i.test(c)); if(pc){ chosen=tb; pcol=pc; console.log("USING "+tb+" (price col: "+pc+") cols: "+cols.join(",")); break; } }
 }
 const sv=(await p.query("SELECT id,name,slug,color,flag,trial,channels,movies,series FROM servers ORDER BY sort,id")).rows;
 for(const x of sv){
   let from="";
   if(chosen){ try{ const r=(await p.query("SELECT min("+pcol+")::numeric m FROM "+chosen+" WHERE server_id=$1 AND "+pcol+">0",[x.id])).rows[0]; from=r&&r.m?r.m:""; }catch(e){ from="?"; } }
   console.log(JSON.stringify({n:x.name,slug:x.slug,c:x.color,flag:x.flag,trial:x.trial,ch:x.channels,vod:x.movies,ser:x.series,from:from}));
 }
}catch(e){console.log("ERR",e.message);} await p.end();})();' 2>&1 | head -40 )
