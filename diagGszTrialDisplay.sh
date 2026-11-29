#!/usr/bin/env bash
# diagGszTrialDisplay — READ-ONLY. How galaxyzayron decides a product shows a free trial (the real gate),
# + full bot product structure for BosTV vs Strong8K, + any gsz trial-enable table. Changes nothing.
set +e
G=/opt/gsz

echo "############ 1. gsz customer trial display — where + gate ############"
grep -rniE "trial" "$G/routes/iptv.js" "$G/lib/storefront.js" "$G/views/product.ejs" "$G/routes/checkout.js" 2>/dev/null | grep -iE "show|hide|button|enabled|has_?trial|can_?trial|trial_ok|offer|display|:trial|trial:" | grep -vE 'node_modules' | head -25
echo "-- any trial-enable table / column in gsz --"
( cd "$G" && NODE_PATH="$G/node_modules" node -e '
const {Pool}=require("pg");require("dotenv").config();const p=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,database:process.env.DB_NAME,user:process.env.DB_USER,password:process.env.DB_PASS});
(async()=>{try{
 const t=(await p.query("SELECT table_name FROM information_schema.tables WHERE table_schema=\x27public\x27 AND table_name ILIKE \x27%trial%\x27 ORDER BY table_name")).rows.map(x=>x.table_name);
 console.log("  trial tables: "+(t.join(", ")||"(none)"));
 const c=(await p.query("SELECT table_name,column_name FROM information_schema.columns WHERE table_schema=\x27public\x27 AND column_name ILIKE \x27%trial%\x27 AND table_name IN (\x27products\x27,\x27product_plans\x27,\x27bot_products\x27) ORDER BY table_name")).rows;
 c.forEach(x=>console.log("  col "+x.table_name+"."+x.column_name));
 for(const tb of t){ const cols=(await p.query("SELECT column_name FROM information_schema.columns WHERE table_name=$1",[tb])).rows.map(x=>x.column_name); console.log("  "+tb+" cols: "+cols.join(",")); try{ const rows=(await p.query("SELECT * FROM "+tb+" LIMIT 6")).rows; rows.forEach(r=>console.log("     "+JSON.stringify(r).slice(0,180))); }catch(e){} }
}catch(e){console.log("  ERR",e.message);} await p.end();})();' 2>&1 | head -40 )

echo
echo "############ 2. Full bot product JSON — BosTV(SKU-00043) vs Strong8K(SKU-00117) ############"
( cd "$G" && NODE_PATH="$G/node_modules" node -e '
require("dotenv").config();const botapi=require("/opt/gsz/lib/botapi");
(async()=>{try{
 const list=await botapi.getProducts(true);
 ["SKU-00043","SKU-00117","SKU-00036"].forEach(sku=>{ const p=list.find(x=>String(x.sku)===sku); console.log("\n== "+sku+" ==\n"+(p?JSON.stringify(p,null,0):"(not found)").slice(0,700)); });
}catch(e){console.log("ERR",e.message);} })();' 2>&1 | head -40 )

echo
echo "############ 3. How gsz product_plans ties to a trial (bot_sku + trial?) ############"
( cd "$G" && NODE_PATH="$G/node_modules" node -e '
const {Pool}=require("pg");require("dotenv").config();const p=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,database:process.env.DB_NAME,user:process.env.DB_USER,password:process.env.DB_PASS});
(async()=>{try{
 const r=(await p.query("SELECT pr.name, pl.label, pl.bot_sku FROM product_plans pl JOIN products pr ON pr.id=pl.product_id JOIN categories c ON c.id=pr.category_id WHERE c.slug=\x27iptv\x27 AND pl.bot_sku IS NOT NULL ORDER BY pr.name LIMIT 20")).rows;
 r.forEach(x=>console.log("  "+String(x.name).slice(0,20).padEnd(20)+" "+String(x.label).slice(0,24).padEnd(24)+" "+x.bot_sku));
}catch(e){console.log("  ERR",e.message);} await p.end();})();' 2>&1 | head -25 )
