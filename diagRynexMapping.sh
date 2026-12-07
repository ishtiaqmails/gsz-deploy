#!/usr/bin/env bash
# diagRynexMapping.sh — READ-ONLY. For zayron.tv's new "Rynex IPTV" server: confirm it's mapped to a
# bot product and run zayron's REAL resolver (lib/orderDispatch.resolvePackage) against each of the
# server's website plans — exactly what checkout/renewal does — so we see which plans map cleanly
# and which would drop to review. No writes, no orders, no credits.
set +e
Z=/opt/zayron
cat > /tmp/_rynex.js <<'NODE'
(async()=>{
  const Z='/opt/zayron';
  try{require(Z+'/node_modules/dotenv').config({path:Z+'/.env'});}catch(e){}
  const {Pool}=require(Z+'/node_modules/pg'); const E=process.env;
  const pool=new Pool({host:E.DB_HOST||'127.0.0.1',port:+(E.DB_PORT||5432),user:E.DB_USER,password:String(E.DB_PASS||''),database:E.DB_NAME});
  const q=(s,a)=>pool.query(s,a||[]);
  try{
    const sv=(await q("SELECT * FROM servers WHERE name ILIKE '%rynex%' OR slug ILIKE '%rynex%' ORDER BY id DESC LIMIT 1")).rows[0];
    if(!sv){ console.log('No server matching "Rynex" found in zayron.'); await pool.end(); return; }
    console.log('SERVER: id='+sv.id+'  name="'+sv.name+'"  slug='+sv.slug+'  bot_sku='+(sv.bot_sku||'(none)')+'  reseller_pid='+(sv.reseller_pid||'')+'  trial='+sv.trial);
    if(!sv.bot_sku){ console.log('\n*** NOT MAPPED: this server has no bot_sku — nothing will auto-deliver until you set Admin -> edit server -> Bot product. ***'); }

    // discover the per-server plans table
    const tcols=(await q("SELECT table_name, string_agg(column_name,',' ORDER BY ordinal_position) cols FROM information_schema.columns WHERE table_schema='public' GROUP BY table_name HAVING bool_or(column_name='server_id')")).rows;
    console.log('\ntables with server_id: '+tcols.map(t=>t.table_name).join(', '));
    let planTable=null,labelCol=null;
    for(const t of tcols){ const cols=t.cols.split(','); if(['orders','trials'].includes(t.table_name)) continue; if(cols.includes('label')||cols.some(c=>/plan|duration|price|month/i.test(c))){ planTable=t.table_name; labelCol=cols.includes('label')?'label':(cols.find(c=>/name|title/i.test(c))||null); break; } }
    let webPlans=[];
    if(planTable){
      const rows=(await q('SELECT * FROM '+planTable+' WHERE server_id=$1 ORDER BY 1',[sv.id])).rows;
      console.log('\nWEBSITE PLANS in "'+planTable+'" for Rynex: '+rows.length);
      rows.forEach(r=>{ const lbl=r[labelCol]||r.label||r.name||r.title||''; const extra=Object.fromEntries(Object.entries(r).filter(([k])=>/duration|days|month|price|content|type|adult/i.test(k))); console.log('   - "'+lbl+'"  '+JSON.stringify(extra)); webPlans.push({label:String(lbl),content:String(r.content_type||r.type||'')}); });
    } else { console.log('\n(could not auto-find a per-server plans table — will test common durations instead)'); }

    // bot product + resolver
    let disp=null,api=null;
    try{ disp=require(Z+'/lib/orderDispatch'); }catch(e){ console.log('cannot load orderDispatch: '+e.message); }
    try{ api=require(Z+'/lib/gszApi'); }catch(e){}
    console.log('\ngsz-api configured: '+(api&&api.configured?api.configured():'(unknown)'));
    if(api&&sv.bot_sku){
      try{ const prod=await api.getProducts(); const list=(prod&&prod.products)||[]; const p=list.find(x=>String(x.sku)===String(sv.bot_sku));
        if(!p){ console.log('BOT PRODUCT sku='+sv.bot_sku+': NOT FOUND in bot catalog (wrong sku?)'); }
        else{ console.log('BOT PRODUCT: "'+p.name+'"  sku='+p.sku+'  delivery_type='+p.delivery_type);
          console.log('  bot plans: '+((p.plans||[]).map(x=>'"'+x.label+'"[key='+x.plan_key+']').join('  |  ')||'(none)'));
          console.log('  bot types: '+((p.types||[]).map(x=>x.key).join(', ')||'(none)')); }
      }catch(e){ console.log('getProducts error: '+e.message); }
    }

    if(disp&&sv.bot_sku){
      if(!webPlans.length){ webPlans=[{label:'1 Month'},{label:'3 Months'},{label:'6 Months'},{label:'12 Months'}]; }
      console.log('\n=== MAPPING TEST — what checkout/renewal will resolve for each plan ===');
      for(const wp of webPlans){
        const ct=/adult|18|xxx/i.test(wp.content)?'adult':'family';
        let r; try{ r=await disp.resolvePackage(sv.bot_sku, wp.label, ct); }catch(e){ r={ok:false,error:e.message}; }
        console.log('   "'+wp.label+'" ('+ct+')  ->  '+(r.ok?('OK   plan_key='+r.plan_key+'  type='+r.type+'  botPlan="'+r.label+'"'):('FAIL  '+r.error)));
      }
    }
  }catch(e){ console.log('ERR', e.message); }
  await pool.end();
})();
NODE
node /tmp/_rynex.js; rm -f /tmp/_rynex.js
