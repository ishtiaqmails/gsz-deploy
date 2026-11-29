#!/usr/bin/env bash
# diagTrialSync — READ-ONLY. (A) zayron card-footer CSS (overlap), (B) how galaxyzayron derives trial
# availability from the reseller bot, (C) a bot /api/products sample's fields (trial signal?), (D) zayron's
# trial source + per-server bot mapping. Changes nothing.
set +e
Z=/opt/zayron; G=/opt/gsz; H="$Z/views/site-template.html"

echo "############ A. zayron card-footer CSS (.card-f/.try/.from/.cardhint) ############"
grep -nE "\.card-f\b|\.try\b|\.try\.no|\.try\.planscta|\.planscta|\.cardhint|\.from\b|\.prow-b|\.plans-f" "$H" 2>/dev/null | head -40

echo
echo "############ B. galaxyzayron — how trial availability is decided (bot-driven?) ############"
grep -rniE "trial" "$G/lib" "$G/routes" 2>/dev/null | grep -vE 'node_modules|\.retired|\.bak' | grep -iE "bot|product|avail|has_trial|trial_enabled|generate-trial|getProducts|sku|stock" | head -30
echo "-- bot_products columns (trial field?) --"
( cd "$G" && NODE_PATH="$G/node_modules" node -e 'const {Pool}=require("pg");require("dotenv").config();const p=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,database:process.env.DB_NAME,user:process.env.DB_USER,password:process.env.DB_PASS});p.query("SELECT column_name FROM information_schema.columns WHERE table_name=\x27bot_products\x27 ORDER BY ordinal_position").then(r=>{console.log("  "+r.rows.map(x=>x.column_name).join(", "));return p.end();}).catch(e=>{console.log("ERR",e.message);process.exit(0);});' 2>&1 | head )

echo
echo "############ C. Reseller bot /api/products — one product's fields (trial signal) ############"
( cd "$G" && NODE_PATH="$G/node_modules" node -e '
require("dotenv").config();
const botapi=require("/opt/gsz/lib/botapi");
(async()=>{try{
 const list=await botapi.getProducts(true);
 console.log("products: "+(list&&list.length));
 if(list&&list.length){
   const keys=new Set(); list.slice(0,40).forEach(p=>Object.keys(p).forEach(k=>keys.add(k)));
   console.log("union of keys: "+[...keys].join(", "));
   const trialish=[...keys].filter(k=>/trial/i.test(k));
   console.log("trial-ish keys: "+(trialish.join(", ")||"(none)"));
   // show a sample iptv product
   const s=list.find(p=>/iptv|tv|ott/i.test((p.name||p.category||"")))||list[0];
   console.log("sample: "+JSON.stringify(s).slice(0,500));
 }
}catch(e){console.log("ERR",e.message);} })();' 2>&1 | head -20 )

echo
echo "############ D. zayron trial source + per-server bot mapping ############"
grep -rniE "SET trial|trial\b" "$Z/routes/admin.js" 2>/dev/null | grep -iE "trial" | grep -iE "set|update|checkbox|reseller|bot|sync|provider" | head -15
( cd "$Z" && NODE_PATH="$Z/node_modules" node -e '
require("dotenv").config();const {Pool}=require("pg");
const p=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,user:process.env.DB_USER,password:process.env.DB_PASS,database:process.env.DB_NAME});
(async()=>{try{
 const cols=(await p.query("SELECT column_name FROM information_schema.columns WHERE table_name=\x27servers\x27 AND (column_name ILIKE \x27%trial%\x27 OR column_name ILIKE \x27%bot%\x27 OR column_name ILIKE \x27%reseller%\x27 OR column_name ILIKE \x27%pid%\x27 OR column_name ILIKE \x27%sku%\x27 OR column_name ILIKE \x27%provider%\x27)")).rows.map(x=>x.column_name);
 console.log("  trial/bot/pid cols on servers: "+cols.join(", "));
 const r=(await p.query("SELECT name, slug, trial, trial_package_id, reseller_pid, bot_sku FROM servers ORDER BY sort,id")).rows;
 r.forEach(x=>console.log("  "+String(x.name).padEnd(22).slice(0,22)+" trial="+JSON.stringify(x.trial)+" tpid="+(x.trial_package_id||"-")+" rpid="+(x.reseller_pid||"-")+" sku="+(x.bot_sku||"-")));
}catch(e){console.log("  ERR",e.message);} await p.end();})();' 2>&1 | head -30 )
