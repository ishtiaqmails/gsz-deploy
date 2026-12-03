#!/usr/bin/env bash
# diagGszRenewal.sh — READ-ONLY. Why does IPTV renewal hand the customer a NEW username?
# Inspects: how the site routes a renewal (renew_line / renew_of -> botapi.renew vs submit-order),
# the botapi renew payload, and RECENT renewal orders (original line username vs what was delivered).
# No renewal is triggered (renewals cost credits). No writes.
set +e
G=/opt/gsz; cd "$G"
echo "================ GSZ IPTV RENEWAL RECON (read-only) ================"

echo; echo "===== 1) checkout.js — how a renewal is routed in fulfill() ====="
grep -nE "renew_line|renew_of|botapi\.renew|botapi\.submitOrder|submitOrder|\.renew\(|renewal_id|renew_status|renewStatus|new_expires|delivered_credentials" routes/checkout.js 2>/dev/null | head -40

echo; echo "===== 1b) the renew_line / renew_of branch bodies ====="
for pat in "renew_line" "renew_of"; do
  LN=$(grep -nE "_ofR?\.$pat|fields\.$pat|if \(_of[RP]?\.$pat" routes/checkout.js 2>/dev/null | head -1 | cut -d: -f1)
  [ -n "$LN" ] && { echo "---- around $pat (line $LN) ----"; sed -n "$((LN>2?LN-2:1)),$((LN+34))p" routes/checkout.js; }
done

echo; echo "===== 2) botapi.js — renew() vs submitOrder() payload + endpoint ====="
for fn in "function renew" "renew =" "function submitOrder" "submitOrder =" "renew-status"; do
  LN=$(grep -nE "$fn" lib/botapi.js 2>/dev/null | head -1 | cut -d: -f1)
  [ -n "$LN" ] && { echo "---- $fn (line $LN) ----"; sed -n "${LN},$((LN+10))p" lib/botapi.js; }
done

echo; echo "===== 3) RECENT renewal orders — original username vs what was delivered ====="
cat > /tmp/_rn.js <<'NODE'
(async()=>{ const G='/opt/gsz';
 try{require(G+'/node_modules/dotenv').config({path:G+'/.env'});}catch(e){}
 const {Pool}=require(G+'/node_modules/pg'); const E=process.env;
 const pool=new Pool({host:E.DB_HOST||'127.0.0.1',port:+(E.DB_PORT||5432),user:E.DB_USER,password:String(E.DB_PASS||''),database:E.DB_NAME});
 try{
  const q=await pool.query("SELECT id, order_no, product_name, plan_label, status, source, created_at, fields, left(COALESCE(delivered_credentials,''),200) AS creds FROM orders WHERE (fields::text ILIKE '%renew_line%' OR fields::text ILIKE '%renew_of%') ORDER BY id DESC LIMIT 8");
  if(!q.rows.length){ console.log('(no renewal orders found with renew_line/renew_of in fields)'); }
  q.rows.forEach(function(o){
   var f=o.fields||{}; var rl=f.renew_line||null; var ro=f.renew_of||null;
   var origUser = rl ? (rl.username||'') : '';
   var deliveredUser = '';
   var m=String(o.creds||'').match(/user(?:name)?\s*[:：]?\s*([^\s\n|,]+)/i); if(m) deliveredUser=m[1];
   console.log('\n• '+o.order_no+'  ['+o.status+'/'+(o.source||'?')+']  '+o.product_name+' — '+(o.plan_label||''));
   console.log('   path: '+(rl?'renew_line':(ro?'renew_of':'?'))+(ro?('  renew_of='+ro):''));
   if(rl) console.log('   renew_line.username (ORIGINAL): '+(origUser||'(none)')+'   version='+(rl.version||'')+'  sku='+(rl.sku||''));
   console.log('   delivered username (to customer):  '+(deliveredUser||'(none/parse)'));
   console.log('   creds head: '+String(o.creds||'').replace(/\n/g,' | ').slice(0,160));
   if(origUser && deliveredUser && origUser.toLowerCase()!==deliveredUser.toLowerCase()) console.log('   ⚠️  USERNAME CHANGED on renewal (original != delivered)');
  });
 }catch(e){ console.log('db err:',e.message); }
 await pool.end();
})();
NODE
node /tmp/_rn.js
rm -f /tmp/_rn.js

echo; echo "===== 4) how the customer STARTS a renewal (hub renew tool -> renew_line) ====="
grep -rnE "renew_line|renew_of|/checkout|renew\b" routes/account.js 2>/dev/null | grep -iE "renew" | head -20
echo; echo "================ END ================"
