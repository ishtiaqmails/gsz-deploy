#!/usr/bin/env bash
# diagRenewBothSites.sh — READ-ONLY. Why does website renewal fail (new username) while the
# bot renews the SAME line fine? Inspect what EACH site sends to the bot's /api/renew:
#  - does it send the PASSWORD (activation_api panels need it) or only a username?
#  - where does the username come from, and is it cleaned?
#  - the fallback-to-new-line path.
# Covers BOTH /opt/gsz (galaxyzayron.store) and /opt/zayron (zayron.tv). No writes, no renew calls, no credits.
set +e

dump_site () {
  local S="$1" NAME="$2"
  echo; echo "################ $NAME  ($S) ################"
  [ -d "$S" ] || { echo "  (dir not present)"; return; }
  cd "$S"

  echo; echo "===== [$NAME] 1) the renewal REQUEST builder — what is sent to the bot ====="
  grep -rnE "\.renew\(|renew\(|/api/renew|renewal_id|enqueueRenew|renewLine|submitOrder|botapi\.renew|password|passwd|\.pass\b|raw:" \
    routes lib 2>/dev/null | grep -ivE "node_modules|renewal_url|forgot|reset.?password|smtp|bcrypt" | grep -iE "renew|/api/renew|password|raw:" | head -30

  echo; echo "===== [$NAME] 2) botapi/botQueue renew payload shape ====="
  for f in lib/botapi.js lib/botQueue.js lib/bot.js; do
    [ -f "$f" ] && { echo "--- $f ---"; grep -nE "renew|/api/renew|function renew|renew =|password|username|raw" "$f" | head -20; }
  done

  echo; echo "===== [$NAME] 3) where the renew USERNAME (and password?) are sourced ====="
  grep -rnE "renew_line|renew_of|original.*user|prior.*order|delivered_credentials|parseCreds|credrender|lineUser|line_user|\.username" \
    routes lib 2>/dev/null | grep -ivE "node_modules" | grep -iE "renew|delivered_credentials|parseCreds|credrender|line_user" | head -25

  echo; echo "===== [$NAME] 4) the fallback that makes a NEW line when renew fails ====="
  grep -rnE "fresh line|new line|undelivered|delete .*renew|_renewOk|renew_err|fall.?through|submitOrder" routes lib 2>/dev/null | grep -ivE "node_modules" | head -15
}

dump_site /opt/gsz    "GSZ / galaxyzayron.store"
dump_site /opt/zayron "ZAYRON / zayron.tv"

echo; echo "################ RECENT WEBSITE RENEWAL ORDERS (both DBs) ################"
probe_db () {
  local S="$1" NAME="$2"
  [ -d "$S" ] || return
  cat > /tmp/_rb.js <<NODE
(async()=>{ const G='$S';
 try{require(G+'/node_modules/dotenv').config({path:G+'/.env'});}catch(e){}
 let Pool; try{Pool=require(G+'/node_modules/pg').Pool;}catch(e){console.log('  [$NAME] no pg');return;}
 const E=process.env;
 const pool=new Pool({host:E.DB_HOST||'127.0.0.1',port:+(E.DB_PORT||5432),user:E.DB_USER,password:String(E.DB_PASS||''),database:E.DB_NAME});
 try{
  const q=await pool.query("SELECT order_no, product_name, status, source, created_at, fields, left(COALESCE(delivered_credentials,''),160) AS creds FROM orders WHERE (fields::text ILIKE '%renew%') ORDER BY id DESC LIMIT 6");
  if(!q.rows.length){ console.log('  [$NAME] (no renewal orders)'); }
  q.rows.forEach(function(o){ var f=o.fields||{}; var rl=f.renew_line||f.renew_of||null;
    var ou = rl ? (rl.username||rl.user||'') : '';
    var hasPw = rl ? !!(rl.password||rl.pass) : false;
    var dm=String(o.creds||'').match(/user(?:name)?\s*[:：]?\s*([^\s\n|,]+)/i); var du=dm?dm[1]:'';
    console.log('\n  • '+o.order_no+' ['+o.status+'/'+(o.source||'?')+'] '+o.product_name);
    console.log('     renew payload username : '+(ou||'(none)')+'   password included to bot? '+(hasPw?'YES':'NO'));
    console.log('     delivered username     : '+(du||'(parse)')+(ou&&du&&ou.toLowerCase()!==du.toLowerCase()?'   <-- CHANGED (new line made)':''));
  });
 }catch(e){ console.log('  [$NAME] db err: '+e.message); }
 await pool.end();
})();
NODE
  echo; echo "----- $NAME -----"; node /tmp/_rb.js; rm -f /tmp/_rb.js
}
probe_db /opt/gsz    "GSZ"
probe_db /opt/zayron "ZAYRON"
echo; echo "################ END ################"
