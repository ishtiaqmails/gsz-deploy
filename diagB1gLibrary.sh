#!/usr/bin/env bash
# diagB1gLibrary.sh — READ-ONLY. Why is B1G "Live" = 0 in the GSZ IPTV Library?
# Inspects the library engine, the live site's own B1G data, on-disk snapshots,
# the DB row, and the worker's last B1G pull. No writes, no restarts. Safe anytime.
set +e
G=/opt/gsz
SLUG="b1g-tv-iptv"
PORT=$(grep -E '^PORT=' "$G/.env" 2>/dev/null | head -1 | cut -d= -f2 | tr -d ' "'\''')
PORT=${PORT:-3900}
echo "================ B1G LIBRARY DIAGNOSTIC (read-only) ================"
echo "gsz=$G  slug=$SLUG  port=$PORT  utc=$(date -u)"

echo; echo "===== 1) Library engine files ====="
ls -la "$G/lib/iptv" 2>/dev/null | head -50
echo "-- routes matching iptv/library --"; ls -la "$G/routes" 2>/dev/null | grep -iE 'iptv|librar'

echo; echo "===== 2) What the LIVE SITE serves for B1G (localhost:$PORT) ====="
for u in "/library/$SLUG/browse.json" "/library/$SLUG" "/api/library/$SLUG" "/internal/iptv/servers" "/library/browse.json?server=$SLUG" "/api/iptv/$SLUG"; do
  code=$(curl -s -o /tmp/_lib.out -w "%{http_code}" "http://127.0.0.1:$PORT$u" 2>/dev/null)
  sz=$(wc -c < /tmp/_lib.out 2>/dev/null)
  echo "--- [$code, ${sz}b] GET $u ---"
  if [ "$code" = "200" ] && [ "${sz:-0}" -gt 2 ]; then head -c 1100 /tmp/_lib.out; echo; fi
done

echo; echo "===== 3) Snapshot files on disk (iptv/library/snapshot/b1g) ====="
FILES=$(find "$G" -maxdepth 5 -type f \( -iname '*iptv*' -o -iname '*librar*' -o -iname '*snapshot*' -o -iname "*b1g*" \) 2>/dev/null | grep -vE 'node_modules|\.map$|\.js$|\.ejs$' | head -40)
echo "$FILES"
echo "-- any B1G snapshot content (first json/gz match) --"
for f in $FILES; do
  case "$f" in
    *b1g*|*B1G*) echo "### $f"; case "$f" in *.gz) zcat "$f" 2>/dev/null | head -c 900;; *) head -c 900 "$f";; esac; echo; ;;
  esac
done

echo; echo "===== 4) DB: iptv/library tables + B1G row ====="
cat > /tmp/_b1gdb.js <<'NODE'
(async()=>{
 const base=process.argv[2];
 try{ try{require(base+'/node_modules/dotenv').config({path:base+'/.env'});}catch(e){}
  const {Client}=require(base+'/node_modules/pg');
  const cfg = process.env.DATABASE_URL ? {connectionString:process.env.DATABASE_URL}
    : {host:process.env.PGHOST||process.env.DB_HOST||'127.0.0.1',
       port:+(process.env.PGPORT||process.env.DB_PORT||5432),
       user:process.env.PGUSER||process.env.DB_USER||'gsz_user',
       password:String(process.env.PGPASSWORD||process.env.DB_PASSWORD||''),
       database:process.env.PGDATABASE||process.env.DB_NAME||'gsz'};
  const c=new Client(cfg); await c.connect();
  const t=await c.query("select table_name from information_schema.tables where table_schema='public' and (table_name ilike '%iptv%' or table_name ilike '%librar%' or table_name ilike '%snapshot%' or table_name ilike '%channel%') order by table_name");
  console.log('candidate tables:', t.rows.map(r=>r.table_name).join(', ')||'(none)');
  const red=(k,v)=>{ if(/pass|secret|token/i.test(k)) return '<redacted>'; if(Buffer.isBuffer(v)) return '<buffer '+v.length+'b>'; if(v&&String(v).length>200) return String(v).slice(0,200)+'…'; return v; };
  for(const r of t.rows){ const tn=r.table_name;
    const cols=(await c.query("select column_name from information_schema.columns where table_schema='public' and table_name=$1",[tn])).rows.map(x=>x.column_name);
    console.log('\n['+tn+'] cols:', cols.join(', '));
    const likeCols=cols.filter(x=>/slug|sku|name|server|panel|key/i.test(x));
    for(const col of likeCols){ try{
      const q=await c.query('select * from "'+tn+'" where "'+col+'"::text ilike $1 limit 2',['%b1g%']);
      if(q.rows.length){ console.log('  >> match on "'+col+'":');
        q.rows.forEach(row=>{ const o={}; for(const k in row) o[k]=red(k,row[k]); console.log('    ',JSON.stringify(o)); });
        break; }
    }catch(e){} }
  }
  await c.end();
 }catch(e){ console.log('DB probe error:', e.message); }
})();
NODE
node /tmp/_b1gdb.js "$G" 2>&1 | head -90
rm -f /tmp/_b1gdb.js /tmp/_lib.out

echo; echo "===== 5) Worker log — last B1G pull (source / counts / errors) ====="
pm2 logs gsz-iptv-worker --nostream --lines 500 2>/dev/null | grep -iE 'b1g|SKU-|live[^a-z]|0 live|live:0|live=0' | tail -45
echo "-- plain worker tail --"
pm2 logs gsz-iptv-worker --nostream --lines 20 2>/dev/null | tail -20
echo; echo "================ END ================"
