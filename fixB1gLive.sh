#!/usr/bin/env bash
# fixB1gLive.sh "<m3u_url>" — pull B1G's library from a working M3U line through the engine's
# own pull.pullSource (same path as the Admin "add source" button), so Live populates on both
# sites. The URL is a RUNTIME ARG — never stored in this repo. Saves the manual source + snapshot
# ONLY if the pull succeeds. No restarts, no other servers touched.
set +e
URL="$1"
if [ -z "$URL" ]; then echo 'usage: bash fixB1gLive.sh "<m3u_url>"'; exit 1; fi
export U="$URL"
node <<'NODE'
(async () => {
  const G = '/opt/gsz', url = process.env.U, SLUG = 'b1g-tv-iptv', NAME = 'B1G TV IPTV';
  try { require(G + '/node_modules/dotenv').config({ path: G + '/.env' }); } catch (e) {}
  const { Pool } = require(G + '/node_modules/pg');
  const E = process.env;
  const pool = new Pool({ host: E.DB_HOST || '127.0.0.1', port: +(E.DB_PORT || 5432), user: E.DB_USER, password: String(E.DB_PASS || ''), database: E.DB_NAME, max: 3 });
  const pull = require(G + '/lib/iptv/pull.js');
  const red = u => String(u).replace(/(password=)[^&]*/i, '$1***').replace(/(username=)[^&]*/i, '$1***');
  console.log('B1G library fix — source:', red(url));
  console.log('utc', new Date().toISOString());

  const before = (await pool.query("select live_count,vod_count,series_count,last_source,last_via,updated_at from iptv_library where server_key=$1", [SLUG])).rows[0];
  console.log('before:', JSON.stringify(before || {}));

  const src = { server_key: SLUG, name: NAME, kind: 'm3u', m3u_url: url, host: null, username: null, password: null };
  let r; const t0 = Date.now();
  try { r = await pull.pullSource(pool, src); } catch (e) { r = { ok: false, error: e.message }; }
  console.log('pullSource (' + (Date.now() - t0) + 'ms):', JSON.stringify(r));

  if (r && r.ok) {
    await pool.query("INSERT INTO iptv_manual_sources(server_key,name,kind,m3u_url,host,username,password,active) VALUES($1,$2,'m3u',$3,null,null,null,true) ON CONFLICT (server_key) DO UPDATE SET name=$2,kind='m3u',m3u_url=$3,host=null,username=null,password=null,active=true", [SLUG, NAME, url]);
    const after = (await pool.query("select live_count,vod_count,series_count,raw_live,last_source,last_via,updated_at from iptv_library where server_key=$1", [SLUG])).rows[0];
    console.log('after :', JSON.stringify(after || {}));
    console.log('\n>> DONE. Manual source saved + snapshot refreshed. live_count=' + (after && after.live_count));
    console.log('Hard-refresh the B1G page on zayron.tv / galaxyzayron to confirm.');
  } else {
    console.log('\n>> Pull failed — NOTHING saved, snapshot unchanged. reason:', (r && r.error) || 'unknown');
    console.log('If this is a 403 / timeout, zayronb1g.online blocks the datacenter IP too — then B1G must be pulled by the phone agent instead, and I will wire that.');
  }
  await pool.end();
})().catch(e => console.log('error:', e.message));
NODE
