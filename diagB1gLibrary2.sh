#!/usr/bin/env bash
# diagB1gLibrary2.sh — READ-ONLY v2. Pin why B1G "Live" = 0.
# Reads the creds-cache (which line each pull used), the DB snapshot (live/vod/series
# array sizes + source), and how the engine derives "live". No writes, no restarts.
set +e
G=/opt/gsz
SLUG="b1g-tv-iptv"
echo "================ B1G LIBRARY DIAGNOSTIC v2 (read-only) ================"
echo "gsz=$G  slug=$SLUG  utc=$(date -u)"

echo; echo "===== A) creds-cache: which line/source each panel pull used ====="
cat > /tmp/_cc.js <<'NODE'
try{
  const fs=require('fs');
  const j=JSON.parse(fs.readFileSync('/opt/gsz/lib/iptv/.creds-cache.json','utf8'));
  const red=s=>typeof s==='string'?s.replace(/(pass(word)?|pwd)=?[^&\s"']+/ig,'$1=<redacted>'):s;
  const keys=Object.keys(j);
  console.log('cached panels:', keys.join(', '));
  for(const k of keys){
    if(/b1g/i.test(k) || /b1g/i.test(JSON.stringify(j[k]||''))){
      const e=j[k]; const o={};
      for(const f in e){ let v=e[f]; if(/pass|pwd|secret/i.test(f)) v='<redacted>'; else if(typeof v==='string'&&v.length>200) v=v.slice(0,200)+'…'; o[f]=red(v); }
      console.log('\n>> B1G entry ['+k+']:'); console.log(JSON.stringify(o,null,1));
    }
  }
}catch(e){ console.log('creds-cache read error:', e.message); }
NODE
node /tmp/_cc.js 2>&1 | head -60

echo; echo "===== B) DB snapshot for B1G (auto-detect DB creds) ====="
cat > /tmp/_db2.js <<'NODE'
(async()=>{
 const base='/opt/gsz', zlib=require('zlib');
 try{ try{require(base+'/node_modules/dotenv').config({path:base+'/.env'});}catch(e){}
  const EK=Object.keys(process.env);
  const pick=re=>{ for(const k of EK){ if(re.test(k)&&process.env[k]!=null&&process.env[k]!=='') return {k,v:process.env[k]}; } return {k:null,v:undefined}; };
  const {Client}=require(base+'/node_modules/pg');
  let cfg, chosen;
  const url=pick(/^(DATABASE_URL|PG_URL|POSTGRES_URL|DB_URL)$/);
  if(url.v){ cfg={connectionString:url.v}; chosen='via '+url.k; }
  else{
    const h=pick(/^(PGHOST|DB_HOST|DATABASE_HOST|POSTGRES_HOST)$/);
    const p=pick(/^(PGPORT|DB_PORT|POSTGRES_PORT)$/);
    const u=pick(/^(PGUSER|DB_USER|DATABASE_USER|POSTGRES_USER)$/);
    const d=pick(/^(PGDATABASE|DB_NAME|DATABASE_NAME|POSTGRES_DB)$/);
    const pw=pick(/(PG_?PASS(WORD)?|DB_?PASS(WORD)?|DATABASE_?PASS(WORD)?|POSTGRES_?PASS(WORD)?|DB_PWD|PGPASS)/i);
    cfg={host:h.v||'127.0.0.1',port:+(p.v||5432),user:u.v||'gsz_user',password:String(pw.v||''),database:d.v||'gsz'};
    chosen='host='+h.k+' user='+u.k+' db='+d.k+' pass='+(pw.k||'(none found)');
  }
  console.log('DB creds chosen:', chosen);
  console.log('password-ish env keys present:', EK.filter(k=>/PASS|PWD/i.test(k)).join(', ')||'(none)');
  const c=new Client(cfg); await c.connect();
  const t=await c.query("select table_name from information_schema.tables where table_schema='public' and (table_name ilike '%iptv%' or table_name ilike '%librar%' or table_name ilike '%snapshot%' or table_name ilike '%channel%' or table_name ilike '%catalog%') order by table_name");
  console.log('candidate tables:', t.rows.map(r=>r.table_name).join(', ')||'(none)');
  const sum=j=>{const parts=[];const walk=(o,p)=>{if(Array.isArray(o)){if(/live|vod|movie|series|chan/i.test(p))parts.push(p+'['+o.length+']');}else if(o&&typeof o==='object'){for(const k in o){const nk=p?p+'.'+k:k;const v=o[k];if(Array.isArray(v))parts.push(nk+'='+v.length);else if(typeof v==='number'&&/live|vod|movie|series|chan|count/i.test(k))parts.push(nk+'='+v);else if(v&&typeof v==='object')walk(v,nk);}}};walk(j,'');return parts.slice(0,30).join('  ');};
  const show=(k,v)=>{ if(/pass|secret|token/i.test(k))return '<redacted>';
    if(Buffer.isBuffer(v)){ try{return '<gz '+v.length+'b: '+sum(JSON.parse(zlib.gunzipSync(v).toString('utf8')))+'>';}catch(e){ try{return '<json '+v.length+'b: '+sum(JSON.parse(v.toString('utf8')))+'>';}catch(e2){return '<buffer '+v.length+'b>';} } }
    if(typeof v==='string'){ if(v.length>60&&(v[0]==='{'||v[0]==='[')){ try{return '<json: '+sum(JSON.parse(v))+'>';}catch(e){} } if(v.length>220)return v.slice(0,220)+'…'; }
    return v; };
  for(const r of t.rows){ const tn=r.table_name;
    const cols=(await c.query("select column_name,data_type from information_schema.columns where table_schema='public' and table_name=$1",[tn])).rows;
    const colNames=cols.map(x=>x.column_name);
    const likeCols=colNames.filter(x=>/slug|sku|name|server|panel|key/i.test(x));
    let printed=false;
    for(const col of likeCols){ try{
      const q=await c.query('select * from "'+tn+'" where "'+col+'"::text ilike $1 limit 2',['%b1g%']);
      if(q.rows.length){ console.log('\n['+tn+'] match on "'+col+'":');
        q.rows.forEach(row=>{ const o={}; for(const k in row) o[k]=show(k,row[k]); console.log('  '+JSON.stringify(o)); });
        printed=true; break; }
    }catch(e){} }
    if(!printed){ /* table had no b1g row */ }
  }
  await c.end();
 }catch(e){ console.log('DB probe error:', e.message); }
})();
NODE
node /tmp/_db2.js 2>&1 | head -70

echo; echo "===== C) How the engine derives 'live' (pull/fetch/m3u) ====="
grep -niE "live" "$G/lib/iptv/pull.js" "$G/lib/iptv/fetch.js" "$G/lib/iptv/m3u.js" "$G/lib/iptv/clean.js" 2>/dev/null | grep -iE "live_?stream|get_live|category|type|live\b" | head -25

echo; echo "===== D) Worker log — last B1G pull ====="
pm2 logs gsz-iptv-worker --nostream --lines 600 2>/dev/null | grep -iE "b1g" | tail -40
rm -f /tmp/_cc.js /tmp/_db2.js
echo; echo "================ END ================"
