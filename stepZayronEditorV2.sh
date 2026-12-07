#!/usr/bin/env bash
# stepZayronEditorV2 — rebuild zayron.tv admin server editor (ADMIN-ONLY; storefront untouched).
#   - trimmed fields (Name, Logo, Visible, Card/Product description, Country note, Fulfillment,
#     Plans&prices, Offer Adult, App buttons, FAQ, Free trial)
#   - plans AUTO-LOAD from the mapped bot product (labels locked → can never mismatch; prices only)
#   - new servers.sell_adult column (Adult on/off toggle)
#   - removed fields (colour/tags/flag/SEO/per-country) are PRESERVED in DB on update, defaulted on insert;
#     plans are only (re)written when the server is mapped (never wipes a manual server's plans)
# Only routes/admin.js changes. Backup + marker-anchored splice + migration + node --check + restart zayron
# + health 200 + auto-revert. Nothing customer-facing changes here.
set -e
Z=/opt/zayron; cd "$Z"
F="$Z/routes/admin.js"
TS=$(date +%s); B="$Z/.retired/$TS"; mkdir -p "$B"; cp "$F" "$B/admin.js"
T="$(mktemp -d)"
restore(){ cp "$B/admin.js" "$F"; }

# ---------- new serverForm() body ----------
cat > "$T/form.txt" <<'FORMEOF'
async function serverForm(id) {
      let s = { id: 'new', name: '', logo: '', trial: true, description: '', long_desc: '', country_note: '', slug: '', active: true, sell_adult: false, bot_sku: '', trial_package_id: '' };
      let plans = [], apps = [];
      let _tc = { pre_instructions: '', instructions: '', fields_json: '[]' };
      if (id !== 'new') { try { const _cc = await pool.query('SELECT pre_instructions, instructions, fields_json FROM trial_config WHERE server_id=$1', [id]); if (_cc.rows.length) { const r = _cc.rows[0]; _tc.pre_instructions = r.pre_instructions || ''; _tc.instructions = r.instructions || ''; _tc.fields_json = r.fields_json || '[]'; } } catch (e) {} }
      let _botProducts = []; try { const _pp = await require('../lib/gszApi').getProducts(); _botProducts = ((_pp && _pp.products) || []).filter(function (p) { return p.delivery_type === 'iptv'; }); } catch (e) { _botProducts = []; }
      if (id !== 'new') {
        const r = (await pool.query('SELECT * FROM servers WHERE id=$1', [id])).rows[0];
        if (!r) return null;
        s = r;
        plans = (await pool.query('SELECT * FROM server_plans WHERE server_id=$1 ORDER BY sort,id', [id])).rows;
        apps = (await pool.query('SELECT * FROM server_apps WHERE server_id=$1 ORDER BY sort,id', [id])).rows;
      }
      const BOT = {};
      _botProducts.forEach(function (p) {
        const pls = (Array.isArray(p.plans) ? p.plans : []).filter(function (x) { return String(x.plan_key || '').toLowerCase() !== 'trial' && !/trial/i.test(x.label || ''); }).map(function (x) { return { key: String(x.plan_key || ''), label: String(x.label || '') }; });
        const types = (Array.isArray(p.types) ? p.types : []).map(function (t) { return String(t.key); });
        BOT[String(p.sku)] = { plans: pls, adult: types.indexOf('adult') >= 0 };
      });
      const SAVED = {}; plans.forEach(function (p) { SAVED[String(p.label)] = { pkr: (p.price != null ? String(p.price) : ''), usd: (p.price_usd != null ? String(p.price_usd) : '') }; });
      const appRows = apps.map(a => `<div class="srow">
          <select name="app_kind[]" style="max-width:110px">${appKindOpts(a.kind)}</select>
          <input name="app_label[]" placeholder="Android App" value="${esc(a.label)}">
          <input name="app_url[]" placeholder="https://download-link" value="${esc(a.url)}">
          <select name="app_visible[]" style="max-width:88px"><option value="1" ${a.visible !== false ? 'selected' : ''}>Show</option><option value="0" ${a.visible === false ? 'selected' : ''}>Hide</option></select>
          <button type="button" class="del" onclick="this.parentNode.remove()">×</button></div>`).join('');
      let faqArr = []; try { faqArr = JSON.parse(s.faq || '[]'); } catch (e) {}
      if (!faqArr.length) faqArr = [{ q: '', a: '' }];
      const faqRows = faqArr.map(x => `<div class="faq-row"><input name="faq_q[]" placeholder="Question" value="${esc(x.q)}"><textarea name="faq_a[]" placeholder="Answer" rows="2">${esc(x.a)}</textarea><button type="button" class="del" onclick="this.parentNode.remove()">&times;</button></div>`).join('');
      const APPOPTS = JSON.stringify(appKindOpts(''));
      return layout(id === 'new' ? 'Add server' : 'Edit ' + s.name, `
        <h1>${id === 'new' ? 'Add server' : esc(s.name)}</h1>
        <form method="post" action="/admin/servers/${s.id}" enctype="multipart/form-data" id="f">
        <input type="hidden" name="slug" value="${esc(s.slug || '')}">
        <input type="hidden" name="trial_package_id" value="${esc(s.trial_package_id || '')}">
        <div class="card">
          <label style="margin-top:0">Name</label><input name="name" required value="${esc(s.name)}">
          <label>Logo image</label><input type="file" name="logo" accept="image/*"><p class="hint">Full product image at 1000&times;750 px (4:3), JPG/PNG under 500 KB.</p>
          ${s.logo ? `<div class="mt"><img class="thumb" src="${esc(s.logo)}"> <span class="muted">current — upload to replace</span></div>` : ''}
          <label>Show on site?</label><select name="active"><option value="1" ${s.active ? 'selected' : ''}>Visible</option><option value="0" ${!s.active ? 'selected' : ''}>Hidden</option></select>
        </div>
        <div class="card">
          <label style="margin-top:0">Card description (1–2 lines on the card)</label>
          <textarea name="description" maxlength="180">${esc(s.description)}</textarea>
          <label>Product description (full product page)</label>
          <textarea name="long_desc" style="min-height:120px">${esc(s.long_desc)}</textarea>
          <label>Country availability note</label>
          <input name="country_note" value="${esc(s.country_note)}" placeholder="Works worldwide. Not recommended in: United States, Canada">
          <div class="hint">Live channel / movie / series counts sync automatically from galaxyzayron.</div>
        </div>
        <div class="card">
          <label style="margin-top:0">Fulfillment — Bot product</label>
          <p class="muted" style="margin-top:0">Pick the bot server that fills orders. Its plans load below — set a price for each. Leave unmapped to keep this server manual (customers message you on WhatsApp).</p>
          <select name="bot_sku" id="botsku" style="max-width:340px" onchange="renderPlans()">
            <option value="">— Not mapped (manual) —</option>
            ${_botProducts.map(function (p) { return '<option value="' + esc(p.sku) + '"' + (String(s.bot_sku || '') === String(p.sku) ? ' selected' : '') + '>' + esc(p.name) + ' (' + esc(p.sku) + ')</option>'; }).join('')}
          </select>
        </div>
        <div class="card">
          <label style="margin-top:0">Plans &amp; prices</label>
          <p class="muted" style="margin-top:0">Durations come from the bot product — set the price for each. Leave a price blank to not sell that duration. USD blank = auto-convert.</p>
          <div id="plans"></div>
          <div id="adultWrap" style="display:none;margin-top:12px;padding:12px 14px;border:1px dashed #d8e0ef;border-radius:11px;background:#fbfcff">
            <label style="margin:0;display:flex;align-items:center;gap:9px;font-weight:600"><input type="checkbox" name="sell_adult" value="1" ${s.sell_adult ? 'checked' : ''} style="width:auto"> Offer Adult (18+) version <span class="muted" style="font-weight:400">— same prices; customer picks Family / Adult at checkout</span></label>
          </div>
        </div>
        <div class="card">
          <label style="margin-top:0">App download buttons (shown on the product page)</label>
          <div class="sub-rows" id="apps">${appRows}</div>
          <button type="button" class="btn ghost sm" onclick="addApp()">+ Add app button</button>
        </div>
        <div class="card">
          <label style="margin-top:0">Product FAQ</label>
          <button type="button" class="btn ghost sm" onclick="aiFaq(this)">&#10024; Generate FAQ with AI</button>
          <style>.faq-row{display:flex;gap:8px;margin:7px 0;align-items:flex-start}.faq-row input{max-width:38%}.faq-row textarea{flex:1}@media(max-width:560px){.faq-row{flex-direction:column}.faq-row input{max-width:100%}}</style>
          <div class="sub-rows" id="faqs">${faqRows}</div>
          <button type="button" class="btn ghost sm" onclick="addFaq()">+ Add FAQ</button>
        </div>
        <div class="card">
          <label style="margin-top:0">Free trial</label>
          <div class="row"><div><label>Offer a free trial?</label><select name="trial"><option value="1" ${s.trial ? 'selected' : ''}>Yes</option><option value="0" ${!s.trial ? 'selected' : ''}>No</option></select></div></div>
          <label>While generating — message</label><textarea name="pre_instructions" rows="2">${esc(_tc.pre_instructions)}</textarea>
          <label>Setup instructions (shown with login)</label><textarea name="instructions" rows="3">${esc(_tc.instructions)}</textarea>
          <input type="hidden" name="fields_json" value='${esc(_tc.fields_json)}'>
        </div>
        <div class="row"><div><button class="btn" type="submit">Save server</button>
          <a class="btn ghost" href="/admin/servers">Cancel</a></div>
          <div class="right">${id !== 'new' ? `<button class="btn red" formaction="/admin/servers/${s.id}/delete" formnovalidate>Delete</button>` : ''}</div></div>
        </form>
        <script>
        var BOT = ${JSON.stringify(BOT)};
        var SAVED = ${JSON.stringify(SAVED)};
        var APPOPTS = ${APPOPTS};
        function escv(v){return String(v==null?'':v).replace(/"/g,'&quot;');}
        function renderPlans(){
          var sku=document.getElementById('botsku').value, box=document.getElementById('plans'), aw=document.getElementById('adultWrap'), b=BOT[sku];
          if(!b){ box.innerHTML='<p class="muted">Not mapped — this server is manual (customers message you on WhatsApp). Map a bot product to sell plans on the site.</p>'; aw.style.display='none'; return; }
          box.innerHTML=b.plans.map(function(p){ var sv=SAVED[p.label]||{pkr:'',usd:''};
            return '<div class="srow"><div style="min-width:150px;font-weight:600">'+p.label+' <span class="muted" style="font-weight:400;font-size:11px">from bot</span></div>'
              +'<input type="hidden" name="plan_label[]" value="'+escv(p.label)+'">'
              +'<input name="plan_price[]" placeholder="PKR price" value="'+escv(sv.pkr)+'" style="max-width:120px">'
              +'<input name="plan_usd[]" placeholder="USD $ (auto)" value="'+escv(sv.usd)+'" style="max-width:120px"></div>';
          }).join('');
          aw.style.display=b.adult?'block':'none';
        }
        function addApp(){var d=document.createElement('div');d.className='srow';
          d.innerHTML='<select name="app_kind[]" style="max-width:110px">'+APPOPTS+'</select><input name="app_label[]" placeholder="Android App"><input name="app_url[]" placeholder="https://download-link"><select name="app_visible[]" style="max-width:88px"><option value="1">Show</option><option value="0">Hide</option></select><button type="button" class="del" onclick="this.parentNode.remove()">×</button>';
          document.getElementById('apps').appendChild(d);}
        function faqRowEl(q,a){var d=document.createElement('div');d.className='faq-row';d.innerHTML='<input name="faq_q[]" placeholder="Question"><textarea name="faq_a[]" placeholder="Answer" rows="2"></textarea><button type="button" class="del" onclick="this.parentNode.remove()">&times;</button>';d.querySelector('input').value=q||'';d.querySelector('textarea').value=a||'';return d;}
        function addFaq(){document.getElementById('faqs').appendChild(faqRowEl('',''));}
        function aiFaq(btn){var name=(document.querySelector('[name=name]')||{}).value||'';var old=btn.textContent;btn.textContent='...';btn.disabled=true;
          fetch('/admin/ai/generate',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({kind:'faq',name:name})}).then(function(r){return r.json();}).then(function(d){btn.textContent=old;btn.disabled=false;if(!d.ok){alert(d.error||'AI error');return;}var fence=String.fromCharCode(96,96,96);var t=String(d.text).split(fence+'json').join('').split(fence).join('');var a=[];try{a=JSON.parse(t);}catch(e){alert('AI FAQ came back unformatted, try again.');return;}var box=document.getElementById('faqs');box.innerHTML='';a.forEach(function(x){box.appendChild(faqRowEl(x.q,x.a));});});}
        renderPlans();
        </script>`, '/admin/servers');
    }
FORMEOF

# ---------- new cols + insert/update block ----------
cat > "$T/cols.txt" <<'COLSEOF'
const cols = {
          name: b.name,
          trial: b.trial === '1', description: b.description || '',
          long_desc: b.long_desc || '', country_note: b.country_note || '',
          slug, active: b.active === '1',
          sell_adult: b.sell_adult === '1',
          trial_package_id: (b.trial_package_id || '').trim(),
          bot_sku: (b.bot_sku || '').trim() || null,
        };
        if (logo) cols.logo = logo;
        const FQ = arr(b.faq_q), FA = arr(b.faq_a); const faqPairs = [];
        for (let i = 0; i < FQ.length; i++) { if (String(FQ[i]).trim()) faqPairs.push({ q: FQ[i], a: FA[i] || '' }); }
        cols.faq = JSON.stringify(faqPairs);

        let sid;
        if (req.params.id === 'new') {
          const colsNew = Object.assign({ status: 'online', color: '#0047FF', channels: '', movies: '', series: '', price: 0, tags: '', flag: '', seo_title: b.name || '', seo_desc: b.description || '' }, cols);
          if (!('logo' in colsNew)) colsNew.logo = '';
          colsNew.sort = (await pool.query('SELECT COALESCE(MAX(sort),-1)+1 n FROM servers')).rows[0].n;
          const keys = Object.keys(colsNew);
          const ph = keys.map((_, i) => '$' + (i + 1)).join(',');
          const r = await pool.query(`INSERT INTO servers(${keys.join(',')}) VALUES(${ph}) RETURNING id`, keys.map(k => colsNew[k]));
          sid = r.rows[0].id;
        } else {
          sid = parseInt(req.params.id);
          const keys = Object.keys(cols);
          const set = keys.map((k, i) => `${k}=$${i + 1}`).join(',');
          await pool.query(`UPDATE servers SET ${set} WHERE id=$${keys.length + 1}`, [...keys.map(k => cols[k]), sid]);
        }


COLSEOF

# ---------- new plans block (mapped-only; sets base price from cheapest plan) ----------
cat > "$T/plans.txt" <<'PLANSEOF'
// plans: durations come from the bot product — only (re)write when mapped; never wipe a manual server's plans
        if ((b.bot_sku || '').trim()) {
          await pool.query('DELETE FROM server_plans WHERE server_id=$1', [sid]);
          const L = arr(b.plan_label), P = arr(b.plan_price), PUSD = arr(b.plan_usd);
          let minPkr = null;
          for (let i = 0; i < L.length; i++) {
            if (!String(L[i]).trim()) continue;
            const pkr = parseFloat(P[i]) || 0;
            await pool.query('INSERT INTO server_plans(server_id,label,price,price_usd,save,sort) VALUES($1,$2,$3,$4,$5,$6)',
              [sid, L[i], pkr, parseFloat(PUSD[i]) || 0, 0, i]);
            if (pkr > 0 && (minPkr === null || pkr < minPkr)) minPkr = pkr;
          }
          if (minPkr !== null) { try { await pool.query('UPDATE servers SET price=$1 WHERE id=$2', [minPkr, sid]); } catch (e) {} }
        }

PLANSEOF

# ---------- per-country: only touch when the form sent it (new editor omits it → preserve) ----------
cat > "$T/cp.txt" <<'CPEOF'
// per-country price overrides: only when the form sent them (new editor omits them — preserve existing)
        if (b.cp_cc !== undefined) {
          await pool.query('DELETE FROM country_prices WHERE server_id=$1', [sid]);
          const CC = arr(b.cp_cc), CL = arr(b.cp_label), CP = arr(b.cp_price);
          for (let i = 0; i < CC.length; i++) {
            if (!String(CC[i]).trim() || !String(CL[i]).trim()) continue;
            await pool.query('INSERT INTO country_prices(server_id,cc,plan_label,price) VALUES($1,$2,$3,$4)',
              [sid, String(CC[i]).toLowerCase(), CL[i], parseFloat(CP[i]) || 0]);
          }
        }

CPEOF

# ---------- applier: marker-anchored splices ----------
cat > "$T/applier.js" <<'APPLIEREOF'
'use strict';
const fs = require('fs');
const F = process.argv[2];
const T = process.argv[3];
let s = fs.readFileSync(F, 'utf8');
if (s.indexOf('sell_adult') >= 0) { console.log('ALREADY PATCHED'); process.exit(0); }
const rd = p => fs.readFileSync(T + '/' + p, 'utf8');

function splice(startIdx, endIdx, repl, what) {
  if (startIdx < 0 || endIdx < 0 || endIdx < startIdx) { console.error('ABORT: markers for ' + what); process.exit(5); }
  s = s.slice(0, startIdx) + repl + s.slice(endIdx);
}

// 1) replace serverForm() function
{ const a = s.indexOf('async function serverForm(id) {');
  const b = s.indexOf("router.post('/servers/reorder'", a >= 0 ? a : 0);
  splice(a, b, rd('form.txt') + '\n\n    ', 'serverForm'); }

// 2) replace cols + insert/update
{ const anc = s.indexOf("name: b.name, color: b.color");
  const a = anc >= 0 ? s.lastIndexOf('const cols = {', anc) : -1;
  const b = s.indexOf('// trial cooldown (days)', a >= 0 ? a : 0);
  splice(a, b, rd('cols.txt') + '\n        ', 'cols'); }

// 3) replace plans block
{ const a = s.indexOf('// plans: wipe + reinsert');
  const b = s.indexOf('// app-download buttons: wipe + reinsert', a >= 0 ? a : 0);
  splice(a, b, rd('plans.txt') + '\n        ', 'plans'); }

// 4) guard per-country block
{ const a = s.indexOf('// per-country price overrides: wipe + reinsert');
  const b = s.indexOf('pingIndexNow(', a >= 0 ? a : 0);
  splice(a, b, rd('cp.txt') + '\n        ', 'per-country'); }

fs.writeFileSync(F, s);
console.log('PATCHED OK');
APPLIEREOF

OUT=$(node "$T/applier.js" "$F" "$T") || { echo "$OUT"; echo "patch aborted — nothing changed"; rm -rf "$T"; exit 1; }
echo "$OUT"
if [ "$OUT" = "ALREADY PATCHED" ]; then rm -rf "$T"; echo "No change needed."; exit 0; fi
rm -rf "$T"

node --check "$F" || { echo "syntax error — reverting (no restart)"; restore; exit 1; }
grep -q "sell_adult" "$F" || { echo "patch marker missing — reverting"; restore; exit 1; }
grep -q "renderPlans" "$F" || { echo "form marker missing — reverting"; restore; exit 1; }

# migration: add sell_adult column (idempotent)
cat > /tmp/_mig.js <<'MIG'
(async()=>{const Z='/opt/zayron';try{require(Z+'/node_modules/dotenv').config({path:Z+'/.env'});}catch(e){}
const {Pool}=require(Z+'/node_modules/pg');const E=process.env;
const pool=new Pool({host:E.DB_HOST||'127.0.0.1',port:+(E.DB_PORT||5432),user:E.DB_USER,password:String(E.DB_PASS||''),database:E.DB_NAME});
try{await pool.query("ALTER TABLE servers ADD COLUMN IF NOT EXISTS sell_adult boolean DEFAULT false");console.log('MIG OK');}catch(e){console.log('MIG ERR',e.message);process.exitCode=3;}
await pool.end();})();
MIG
node /tmp/_mig.js; MIGRC=$?; rm -f /tmp/_mig.js
[ "$MIGRC" = "0" ] || { echo "migration failed — reverting (no restart)"; restore; exit 1; }

pm2 restart zayron >/dev/null 2>&1 || pm2 restart zayron
HC=000
for i in $(seq 1 15); do sleep 1; HC=$(curl -s -o /dev/null -w "%{http_code}" "https://zayron.tv/" 2>/dev/null || echo 000); [ "$HC" = "200" ] && break; done
echo "zayron.tv -> $HC"
[ "$HC" = "200" ] || { echo "site not 200 — reverting + restarting"; restore; pm2 restart zayron >/dev/null 2>&1 || true; exit 1; }
echo "DONE (Stage 1): new zayron server editor live (admin-only). Backup at $B"
echo "Open /admin/servers/ -> edit Rynex IPTV to see the new one-click editor."
