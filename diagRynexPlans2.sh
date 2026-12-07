#!/usr/bin/env bash
# diagRynexPlans2.sh — READ-ONLY. Re-check using the REAL plans table (server_plans) for the Rynex
# server (id 54, bot_sku SKU-00160): dump the exact website plans you created and run zayron's
# resolver against each one's own label + content type. Plus an explicit Adult sanity check. No writes.
set +e
cat > /tmp/_ryn2.js <<'NODE'
(async()=>{
  const Z='/opt/zayron', SKU='SKU-00160';
  try{require(Z+'/node_modules/dotenv').config({path:Z+'/.env'});}catch(e){}
  const {Pool}=require(Z+'/node_modules/pg'); const E=process.env;
  const pool=new Pool({host:E.DB_HOST||'127.0.0.1',port:+(E.DB_PORT||5432),user:E.DB_USER,password:String(E.DB_PASS||''),database:E.DB_NAME});
  const q=(s,a)=>pool.query(s,a||[]);
  try{
    const sv=(await q("SELECT id,name,bot_sku FROM servers WHERE name ILIKE '%rynex%' OR slug ILIKE '%rynex%' ORDER BY id DESC LIMIT 1")).rows[0];
    if(!sv){ console.log('Rynex server not found'); await pool.end(); return; }
    const colsRow=(await q("SELECT string_agg(column_name,',' ORDER BY ordinal_position) c FROM information_schema.columns WHERE table_schema='public' AND table_name='server_plans'")).rows[0];
    if(!colsRow||!colsRow.c){ console.log('no server_plans table'); await pool.end(); return; }
    console.log('server_plans columns: '+colsRow.c);
    const rows=(await q("SELECT * FROM server_plans WHERE server_id=$1 ORDER BY 1",[sv.id])).rows;
    console.log('\nRynex website plans ('+rows.length+'):');
    const disp=require(Z+'/lib/orderDispatch');
    for(const r of rows){
      const lbl=String(r.label||r.name||r.title||r.duration||'');
      const ct=String(r.content_type||r.type||'family');
      const meta=Object.fromEntries(Object.entries(r).filter(([k])=>/active|enabled|hidden|price|duration|days|month|sort|content|type/i.test(k)));
      let rr; try{ rr=await disp.resolvePackage(SKU,lbl,ct);}catch(e){rr={ok:false,error:e.message};}
      console.log('  "'+lbl+'" ('+ct+')  '+JSON.stringify(meta));
      console.log('     -> '+(rr.ok?('OK  plan_key='+rr.plan_key+'  type='+rr.type+'  botPlan="'+rr.label+'"'):('FAIL  '+rr.error)));
    }
    let ar; try{ ar=await disp.resolvePackage(SKU,'1 Month','adult'); }catch(e){ ar={ok:false,error:e.message}; }
    console.log('\nAdult availability sanity (1 Month, adult): '+(ar.ok?('OK key='+ar.plan_key+' type='+ar.type):('FAIL '+ar.error)));
  }catch(e){ console.log('ERR', e.message); }
  await pool.end();
})();
NODE
node /tmp/_ryn2.js; rm -f /tmp/_ryn2.js
