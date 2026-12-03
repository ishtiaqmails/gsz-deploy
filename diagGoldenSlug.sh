#!/usr/bin/env bash
# diagGoldenSlug.sh — READ-ONLY. The card joins iptv_library.server_key = products.slug.
# Show, for every live IPTV product, its slug vs the matched library key + the count the card
# would get. A NULL card_count = slug/key mismatch = blank card (the Golden symptom). No writes.
set +e
G=/opt/gsz; cd "$G"
cat > /tmp/_gs.js <<'NODE'
(async()=>{ const G='/opt/gsz';
 try{require(G+'/node_modules/dotenv').config({path:G+'/.env'});}catch(e){}
 const {Pool}=require(G+'/node_modules/pg'); const E=process.env;
 const pool=new Pool({host:E.DB_HOST||'127.0.0.1',port:+(E.DB_PORT||5432),user:E.DB_USER,password:String(E.DB_PASS||''),database:E.DB_NAME});
 try{
  const q=await pool.query(
   "SELECT p.slug AS product_slug, p.name, "+
   " l.server_key AS matched_lib_key, "+
   " COALESCE(l.raw_live, l.live_count) AS card_count "+
   "FROM products p JOIN categories c ON c.id=p.category_id "+
   "LEFT JOIN iptv_library l ON l.server_key = p.slug "+
   "WHERE c.slug='iptv' AND p.active AND NOT p.hidden ORDER BY p.name");
  console.log('PRODUCT SLUG                         | LIB KEY MATCH?        | CARD COUNT');
  console.log('------------------------------------+-----------------------+-----------');
  q.rows.forEach(r=>{
   var bad = (r.matched_lib_key==null);
   console.log(
     (r.product_slug||'(null)').padEnd(35)+' | '+
     (bad?'*** NO MATCH ***':String(r.matched_lib_key)).padEnd(21)+' | '+
     (r.card_count==null?'(blank)':String(r.card_count))+(bad?'   <-- card is blank':''));
  });
  console.log('\n-- library keys that exist but match NO product slug (orphans) --');
  const o=await pool.query(
   "SELECT l.server_key, COALESCE(l.raw_live,l.live_count) AS count FROM iptv_library l "+
   "WHERE NOT EXISTS (SELECT 1 FROM products p WHERE p.slug=l.server_key) ORDER BY l.server_key");
  o.rows.forEach(r=>console.log('   '+r.server_key.padEnd(28)+' count='+r.count));
  if(!o.rows.length) console.log('   (none)');
 }catch(e){ console.log('db err:',e.message); }
 await pool.end();
})();
NODE
node /tmp/_gs.js; rm -f /tmp/_gs.js
