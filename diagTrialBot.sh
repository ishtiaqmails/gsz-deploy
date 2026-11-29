#!/usr/bin/env bash
# diagTrialBot — READ-ONLY. (A) live bot trial flag per SKU (from the reseller bot), (B) whether zayron's own
# bridge (lib/gszApi) can read products+trial. Shows which servers SHOULD show a trial right now. Changes nothing.
set +e
G=/opt/gsz; Z=/opt/zayron

echo "############ A. LIVE bot trial flag per product (via gsz bridge) ############"
( cd "$G" && NODE_PATH="$G/node_modules" node -e '
require("dotenv").config();const botapi=require("/opt/gsz/lib/botapi");
(async()=>{try{
 const list=await botapi.getProducts(true);
 const m={}; list.forEach(p=>{ if(p&&p.sku) m[String(p.sku)]=!!p.trial; });
 // the SKUs zayron servers use:
 const want={"SKU-00117":"Strong 8K","SKU-00116":"Trex","SKU-00036":"B1G","SKU-00039":"5G Zain","SKU-00101":"StarShare","SKU-00030":"Opplex","SKU-00038":"Geo","SKU-00105":"Zum","SKU-00097":"Mega","SKU-00042":"Filex","SKU-00041":"Rolex","SKU-00043":"BosTV","SKU-00155":"Hexa4K"};
 console.log("  SKU         server        bot_trial");
 Object.keys(want).forEach(sku=>console.log("  "+sku+"  "+want[sku].padEnd(12)+"  "+(sku in m?m[sku]:"(not in bot list)")));
 console.log("  -- total products with trial=true: "+Object.values(m).filter(Boolean).length+" / "+list.length);
}catch(e){console.log("  ERR",e.message);} })();' 2>&1 | head -30 )

echo
echo "############ B. zayron bridge (lib/gszApi) — exists? getProducts? configured? ############"
ls -la "$Z/lib/gszApi.js" 2>/dev/null && echo "-- exports --" && grep -nE "module.exports|getProducts|function getProducts|GSZ_BOT|BOT_API|X-API-Key|apiKey|configured" "$Z/lib/gszApi.js" 2>/dev/null | head -20
echo "-- zayron .env bot keys --"
grep -nE "BOT_API|GSZ_BOT|API_KEY|API_URL|178.128" "$Z/.env" 2>/dev/null | sed -E 's/(KEY *= *).*/\1***/' | head
echo "-- test zayron gszApi.getProducts (sku+trial for 5) --"
( cd "$Z" && NODE_PATH="$Z/node_modules" node -e '
require("dotenv").config();
let api=null; try{ api=require("/opt/zayron/lib/gszApi"); }catch(e){ console.log("  require ERR:",e.message); process.exit(0); }
(async()=>{try{
 if(!api.getProducts){ console.log("  no getProducts export; keys: "+Object.keys(api).join(",")); return; }
 const list=await api.getProducts();
 console.log("  zayron got "+(list&&list.length)+" products");
 (list||[]).slice(0,6).forEach(p=>console.log("    "+p.sku+"  trial="+(!!p.trial)+"  "+(p.name||"").slice(0,30)));
}catch(e){console.log("  call ERR:",e.message);} })();' 2>&1 | head -20 )
