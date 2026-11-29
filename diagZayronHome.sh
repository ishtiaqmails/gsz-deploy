#!/usr/bin/env bash
# diagZayronHome — READ-ONLY. Maps the zayron.tv home page + the trial-availability system so the rework
# can be scoped precisely. Changes nothing.
set +e
Z=/opt/zayron; H="$Z/views/site-template.html"

echo "############ A. home template size + section map ############"
echo "lines: $(wc -l < "$H" 2>/dev/null)   bytes: $(wc -c < "$H" 2>/dev/null)"
echo "-- sections / major blocks (<section, data-sec, big comments, h1/h2) --"
grep -nE '<section|data-sec=|<!-- =|id="(hero|trial|servers|players|faq|find|watch|how|pricing|devices|reviews)' "$H" 2>/dev/null | head -50

echo
echo "############ B. TRIAL system — CTA button + copy in the template ############"
grep -niE "trial|free trial|get free|try free|no free" "$H" 2>/dev/null | head -40

echo
echo "############ C. Misleading/static claims to verify (counts, 'every server', guarantees) ############"
grep -niE "20,?000|60,?000|every server|on every|free trial on|always|guarantee|instant|24/7|lifetime|unlimited" "$H" 2>/dev/null | head -30

echo
echo "############ D. servers.trial — which servers actually have a trial ############"
( cd "$Z" && NODE_PATH="$Z/node_modules" node -e '
require("dotenv").config();const {Pool}=require("pg");
const p=new Pool({host:process.env.DB_HOST,port:process.env.DB_PORT,user:process.env.DB_USER,password:process.env.DB_PASS,database:process.env.DB_NAME});
(async()=>{try{
 const cols=(await p.query("SELECT column_name FROM information_schema.columns WHERE table_name=\x27servers\x27 AND (column_name ILIKE \x27%trial%\x27 OR column_name IN (\x27name\x27,\x27slug\x27,\x27active\x27,\x27hidden\x27)) ORDER BY column_name")).rows.map(x=>x.column_name);
 console.log("  trial-ish/key columns: "+cols.join(", "));
 const r=(await p.query("SELECT name, slug, trial FROM servers ORDER BY name")).rows;
 let on=0,off=0; r.forEach(x=>{(x.trial?on++:off++);console.log("  "+String(x.name||"").padEnd(24).slice(0,24)+" trial="+JSON.stringify(x.trial));});
 console.log("  => trial ON: "+on+"  OFF: "+off);
}catch(e){console.log("  ERR",e.message);} await p.end();})();' 2>&1 | head -40 )

echo
echo "############ E. data.js — how each server object exposes trial / CTA to the template ############"
grep -nE "trial|cta|button|ctaText|trialText|\.n\b|freeTrial" "$Z/lib/data.js" 2>/dev/null | head -30
echo "-- the server mapping (what fields go to the page) --"
grep -nE "SERVERS\s*=|servers\.map|\.map\(.*=>.*\{|id:|slug:|name:|trial:|ch:|vod:" "$Z/lib/data.js" 2>/dev/null | head -30

echo
echo "############ F. trial route / how a trial is requested (to know when it's 'unavailable') ############"
grep -rniE "trial" "$Z/routes" 2>/dev/null | grep -vE 'node_modules|\.retired' | head -25
