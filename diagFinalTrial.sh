#!/usr/bin/env bash
# diagFinalTrial — READ-ONLY. zayron gszApi.getProducts shape + the resulting per-server trial state
# (manual AND bot trial.enabled). Changes nothing.
set +e
Z=/opt/zayron; G=/opt/gsz
echo "############ 1. zayron lib/gszApi.js getProducts (shape + cache) ############"
sed -n '1,90p' "$Z/lib/gszApi.js" 2>/dev/null | grep -nE "getProducts|cache|TTL|cget|cset|return|products|Array|module.exports" | head -25

echo
echo "############ 2. Resulting trial state per server: manual AND bot.trial.enabled ############"
( cd "$G" && NODE_PATH="$G/node_modules" node -e '
require("dotenv").config();const botapi=require("/opt/gsz/lib/botapi");const {Pool}=require("pg");
const zenv={}; try{require("fs").readFileSync("/opt/zayron/.env","utf8").split(/\r?\n/).forEach(l=>{var m=l.match(/^([A-Z0-9_]+)\s*=\s*(.*)$/i);if(m)zenv[m[1]]=m[2].replace(/^["\x27]|["\x27]$/g,"").trim();});}catch(e){}
const zp=new Pool({host:zenv.DB_HOST||"127.0.0.1",port:Number(zenv.DB_PORT||5432),user:zenv.DB_USER,password:String(zenv.DB_PASS||""),database:zenv.DB_NAME});
(async()=>{try{
 const list=await botapi.getProducts(true);
 const bt={}; list.forEach(p=>{ if(p&&p.sku){ var t=p.trial; bt[String(p.sku)]=(t&&typeof t==="object")?(t.enabled===true):(t===true); } });
 const sv=(await zp.query("SELECT name, trial, bot_sku FROM servers ORDER BY sort,id")).rows;
 console.log("  SERVER                 manual   bot.enabled   => SHOWS TRIAL");
 sv.forEach(x=>{ var sku=x.bot_sku||""; var botE = sku && (sku in bt) ? bt[sku] : null; var manual = x.trial!==false; var finalShow = sku&&(sku in bt) ? (manual && botE) : manual; console.log("  "+String(x.name).padEnd(22).slice(0,22)+" "+String(manual).padEnd(8)+" "+String(botE===null?"(no sku)":botE).padEnd(13)+" "+(finalShow?"YES":"no")); });
}catch(e){console.log("  ERR",e.message);} await zp.end();})();' 2>&1 | head -30 )
