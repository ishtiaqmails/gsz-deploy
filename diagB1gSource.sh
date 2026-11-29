#!/usr/bin/env bash
# diagB1gSource.sh — READ-ONLY. Is B1G's manual M3U source reachable + does it carry LIVE?
# And how does the engine consume manual sources (so we trigger it the right way)?
# No writes, no restarts. Reads the M3U url from the DB (not hardcoded) and redacts creds.
set +e
G=/opt/gsz
SLUG="b1g-tv-iptv"
echo "================ B1G SOURCE TEST (read-only) ================"
echo "utc=$(date -u)  slug=$SLUG"

echo; echo "===== 1) Manual source(s) on record for B1G ====="
cat > /tmp/_u.js <<'NODE'
(async()=>{ const G='/opt/gsz';
 try{require(G+'/node_modules/dotenv').config({path:G+'/.env'});}catch(e){}
 const {Client}=require(G+'/node_modules/pg'); const E=process.env;
 const c=new Client({host:E.DB_HOST||'127.0.0.1',port:+(E.DB_PORT||5432),user:E.DB_USER,password:String(E.DB_PASS||''),database:E.DB_NAME});
 try{ await c.connect();
  const r=await c.query("select id,kind,m3u_url,host,username,active,created_at from iptv_manual_sources where server_key=$1 order by active desc, created_at desc",[process.argv[1]]);
  require('fs').writeFileSync('/tmp/_b1gsrc.json',JSON.stringify(r.rows));
  r.rows.forEach(row=>{ const u=(row.m3u_url||'').replace(/(password=)[^&]*/i,'$1<redacted>').replace(/(username=)[^&]*/i,'$1<user>'); console.log('src#'+row.id,'kind='+row.kind,'active='+row.active,'added='+row.created_at,'\n   '+(u||('host='+row.host))); });
  if(!r.rows.length) console.log('(no manual sources on record)');
  await c.end();
 }catch(e){ console.log('db err:',e.message); }
})();
NODE
node /tmp/_u.js "$SLUG"

echo; echo "===== 2) Fetch that M3U from this box — reachable? how much LIVE? ====="
cat > /tmp/_t.js <<'NODE'
(()=>{ const fs=require('fs');
 let rows=[]; try{rows=JSON.parse(fs.readFileSync('/tmp/_b1gsrc.json','utf8'));}catch(e){}
 const src=rows.find(r=>r.active&&r.m3u_url)||rows.find(r=>r.m3u_url);
 if(!src){console.log('no manual m3u url to test');return;}
 const u=src.m3u_url; const http=u.startsWith('https')?require('https'):require('http');
 const t0=Date.now();
 const req=http.get(u,{timeout:30000},res=>{
   console.log('HTTP',res.statusCode,'ct='+(res.headers['content-type']||'?'),'server='+(res.headers['server']||'?'));
   if(res.statusCode!==200){ res.resume(); console.log('NOT 200 — source not usable as-is (blocked/expired/wrong url)'); return; }
   let buf=''; res.setEncoding('utf8'); res.on('data',d=>{buf+=d;});
   res.on('end',()=>{
     const lines=buf.split('\n'); let n=0,live=0,vod=0,series=0,lastName='',sample=[];
     for(const raw of lines){ const ln=raw.trim();
       if(ln.startsWith('#EXTINF')){ lastName=(ln.split(',').pop()||'').trim(); n++; }
       else if(ln && !ln.startsWith('#')){
         if(/\/series\//i.test(ln)) series++;
         else if(/\.(mkv|mp4|avi|m4v|mov)(\?|$)/i.test(ln)) vod++;
         else { live++; if(sample.length<10) sample.push(lastName); }
       }
     }
     console.log('REACHABLE ✓  bytes='+buf.length+'  fetch_ms='+(Date.now()-t0));
     console.log('entries='+n+'  =>  LIVE='+live+'  VOD='+vod+'  SERIES='+series);
     console.log('sample live channels:', sample.filter(Boolean).join(' | ')||'(none)');
     if(live>0) console.log('\n>> VERDICT: this source HAS live channels and is reachable — it can populate B1G live.');
     else console.log('\n>> VERDICT: reachable but 0 live classified — this line also has no live bouquet.');
   });
 });
 req.on('timeout',()=>{req.destroy();console.log('TIMEOUT after 30s — host slow or blocking this IP.');});
 req.on('error',e=>console.log('fetch error:',e.code||e.message,'(host unreachable / blocked / DNS).'));
})();
NODE
node /tmp/_t.js

echo; echo "===== 3) How the engine consumes manual sources (trigger path) ====="
grep -rniE "manual|m3u_url|iptv_manual_sources|resync" "$G/lib/iptv" "$G/routes/adminIptv.js" "$G/routes/iptv.js" 2>/dev/null | head -30
echo "-- engine module exports (worker excluded to avoid starting a sweep) --"
node -e "for(const f of ['m3u','pull','credsource','fetch','clean']){try{const m=require('$G/lib/iptv/'+f+'.js');console.log(f+':',Object.keys(m).join(', ')||'(none)');}catch(e){console.log(f+': ERR '+String(e.message).split('\n')[0]);}}"
echo "-- worker: where it chooses a source (grep only) --"
grep -niE "manual|m3u|credsource|source|sweep|stale" "$G/lib/iptv/worker.js" 2>/dev/null | head -20

rm -f /tmp/_u.js /tmp/_t.js /tmp/_b1gsrc.json
echo; echo "================ END ================"
