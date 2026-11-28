#!/usr/bin/env bash
# stepGszOwnerPremium — DEEP SURGERY on the Verification Bot's owner side (website brain).
#  1) Premium owner console: delivery card (Product/Order No/Date/Warranty/Instructions/Login + owner stock footer),
#     plus premium help/menu, stock, orders, order, find, plans, library, autoupdate, price, addstock.
#  2) Owner-first routing — owner commands no longer hijacked by the 4-8 digit verification-code matcher.
#  3) Site-aware verification replies (gsz vs zayron) for NO_SESSION/EXPIRED/LINKED/HAS_WA.
#  Only /opt/gsz/routes/whatsapp.js changes. Backup + atomic patch (abort if any anchor != 1) + node --check
#  + pm2 restart + health 200 + auto-revert. The bot process + zayron are untouched.
set -e
G=/opt/gsz; cd "$G"
PORT=$(grep -E '^PORT=' .env 2>/dev/null | head -1 | cut -d= -f2 | tr -d ' "'\''' ); PORT=${PORT:-3900}
F="$G/routes/whatsapp.js"
TS=$(date +%s); B="$G/.retired/$TS"; mkdir -p "$B"; cp "$F" "$B/whatsapp.js"
revert(){ cp "$B/whatsapp.js" "$F"; pm2 restart gsz >/dev/null 2>&1 || true; }
T="$(mktemp -d)"
CRS=$(tr -cd '\r' < "$F" | wc -c); echo "newline check: CR bytes=$CRS (expect 0 = LF file)"

cat > "$T/ownerCommand.new.js" <<'FN'
  async function ownerCommand(text) {
    const t = String(text || '').trim();
    const NL = String.fromCharCode(10);
    const DIV = '━━━━━━━━━━━━';
    const DOT = '┄┄┄┄┄┄┄┄┄┄┄┄';
    const money = function (pkr, usd) { var x = 'Rs ' + Math.round(pkr || 0).toLocaleString('en-US'); if (usd) x += ' / $' + Number(usd).toFixed(2); return x; };
    const frame = function (title, lines) { return [DIV, title, DIV, ''].concat(lines).join(NL); };
    const fmtDate = function (d) { try { return new Date(d || Date.now()).toLocaleDateString('en-GB', { timeZone: 'Asia/Karachi', day: '2-digit', month: 'short', year: 'numeric' }); } catch (e) { return new Date().toISOString().slice(0, 10); } };
    const warrantyText = function (w) { if (w == null) return ''; var v = String(w).trim(); if (!v) return ''; if (/^\d+$/.test(v)) { var n = parseInt(v, 10); return n > 0 ? (n + ' Days') : ''; } return v; };
    const parseCreds = function (payload) { var raw = String(payload || '').trim(); var em = (raw.match(/[^\s:|,]+@[^\s:|,]+\.[^\s:|,]+/) || [null])[0]; if (em) { var idx = raw.indexOf(em); var rest = raw.slice(idx + em.length).replace(/^[\s:|,\-]+/, '').trim(); return { email: em, password: rest }; } return null; };
    const deliveryCard = function (o) {
      var L = ['🎉 *Order Delivered!*', '', '📦 *Product:* ' + o.product, '🧾 *Order No:* ' + o.orderNo, '📅 *Date:* ' + o.date];
      var w = warrantyText(o.warranty); if (w) L.push('🛡️ *Warranty:* ' + w);
      L.push(DIV);
      var c = parseCreds(o.payload);
      if (c) { L.push('• *Email:* ' + c.email); if (c.password) L.push('• *Password:* ' + c.password); }
      else { L.push('• *Login:*'); L.push(String(o.payload || '').trim()); }
      L.push(DIV);
      var ins = String(o.instructions || '').trim();
      if (ins) { L.push('📌 *Instructions:*'); ins.split(/\r?\n/).map(function (x) { return x.trim(); }).filter(Boolean).forEach(function (line) { L.push('• ' + line.replace(/^[•\-\*]\s*/, '')); }); L.push(DIV); }
      L.push(''); L.push('💚 Thank you for your purchase!');
      return L.join(NL);
    };
    const ownerFooter = function (left) { return NL + NL + DOT + NL + '🔖 _' + left + ' left · marked SOLD on website_'; };

    const _skey = 'ownsess_owner';
    const _sget = async () => { try { const r = (await pool.query("SELECT value FROM wa_settings WHERE key=$1", [_skey])).rows[0]; return r && r.value ? JSON.parse(r.value) : null; } catch (e) { return null; } };
    const _sset = async (v) => { try { await pool.query("INSERT INTO wa_settings(key,value) VALUES($1,$2) ON CONFLICT(key) DO UPDATE SET value=$2, updated_at=now()", [_skey, JSON.stringify(v)]); } catch (e) {} };
    const _sclr = async () => { try { await pool.query("DELETE FROM wa_settings WHERE key=$1", [_skey]); } catch (e) {} };

    if (/^(cancel|x|exit|stop)$/i.test(t)) { await _sclr(); return '✖️ Cancelled. Send *menu* to start again.'; }

    if (/^(m|menu|sell|buy)$/i.test(t)) {
      const rws = (await pool.query("SELECT pl.id, pr.name AS pn, pl.label, pl.price_pkr, pl.price_usd, (SELECT count(*)::int FROM inventory_items i WHERE i.plan_id=pl.id AND i.status='available') AS avail FROM product_plans pl JOIN products pr ON pr.id=pl.product_id WHERE pl.source='inventory' ORDER BY pr.name, pl.sort, pl.id")).rows.filter(function (r) { return r.avail > 0; });
      if (!rws.length) return frame('🛒 *SELL*', ['No own-stock available right now.', '', 'Add stock with:  *addstock <planId>*']);
      const map = {}; const lines = rws.map(function (r, i) { map[i + 1] = r.id; return '*' + (i + 1) + '.*  ' + r.pn + ' — ' + r.label + NL + '     ' + money(r.price_pkr, r.price_usd) + ' · ' + r.avail + ' in stock'; });
      await _sset({ stage: 'pick', map: map, ts: Date.now() });
      return frame('🛒 *SELL — CHOOSE A PRODUCT*', lines.concat(['', 'Reply with the number, or *cancel*.']));
    }
    { const _sess = await _sget();
      if (_sess && _sess.ts && (Date.now() - _sess.ts) < 600000) {
        if (_sess.stage === 'pick' && /^\d+$/.test(t)) {
          const _pid = _sess.map && _sess.map[t];
          if (!_pid) return '⚠️ Invalid number. Send *menu* to see the list again.';
          const _pl = (await pool.query("SELECT pl.id, pr.name AS pn, pl.label, (SELECT count(*)::int FROM inventory_items i WHERE i.plan_id=pl.id AND i.status='available') AS avail FROM product_plans pl JOIN products pr ON pr.id=pl.product_id WHERE pl.id=$1", [_pid])).rows[0];
          if (!_pl || _pl.avail < 1) { await _sclr(); return '⚠️ That item is out of stock now. Send *menu* again.'; }
          await _sset({ stage: 'qty', planId: _pid, name: _pl.pn + ' — ' + _pl.label, avail: _pl.avail, ts: Date.now() });
          return ['📦 *' + _pl.pn + ' — ' + _pl.label + '*', '✅ ' + _pl.avail + ' available', '', 'How many do you want? (reply a number, or *cancel*)'].join(NL);
        }
        if (_sess.stage === 'qty' && /^\d+$/.test(t)) {
          var _qty = Math.min(parseInt(t, 10), 50); if (_qty < 1) return 'Send a quantity of 1 or more, or *cancel*.';
          const _pid = _sess.planId; const _out = [];
          for (var _k = 0; _k < _qty; _k++) { const _ref = 'GSZ-M-' + Math.random().toString(36).slice(2, 7).toUpperCase(); const _g = (await pool.query("UPDATE inventory_items SET status='delivered', order_no=$1, delivered_at=now() WHERE id=(SELECT id FROM inventory_items WHERE plan_id=$2 AND status='available' ORDER BY id LIMIT 1 FOR UPDATE SKIP LOCKED) RETURNING payload", [_ref, _pid])).rows[0]; if (!_g) break; _out.push({ ref: _ref, payload: _g.payload }); }
          await _sclr();
          if (!_out.length) return '⚠️ Out of stock — nothing delivered. Send *menu* again.';
          const _meta = (await pool.query("SELECT pr.name AS pn, pl.label, COALESCE(pl.warranty, pr.warranty) AS warranty, COALESCE(NULLIF(pl.delivery_instructions,''), NULLIF(pl.product_note,''), NULLIF(pr.instructions,''), NULLIF(pr.note,'')) AS instructions FROM product_plans pl JOIN products pr ON pr.id=pl.product_id WHERE pl.id=$1", [_pid])).rows[0] || {};
          const _left = (await pool.query("SELECT count(*)::int n FROM inventory_items WHERE plan_id=$1 AND status='available'", [_pid])).rows[0].n;
          const _prod = (_meta.pn ? (_meta.pn + ' ' + (_meta.label || '')) : _sess.name).trim();
          const cards = _out.map(function (u) { return deliveryCard({ product: _prod, orderNo: u.ref, date: fmtDate(), warranty: _meta.warranty, instructions: _meta.instructions, payload: u.payload }); });
          var bodyOut = cards.join(NL + NL);
          if (_qty > _out.length) bodyOut += NL + NL + '⚠️ _Only ' + _out.length + ' of ' + _qty + ' delivered — stock ran out._';
          return bodyOut + ownerFooter(_left);
        }
      }
    }
    if (/^(help|menu|commands|cmd|owner)$/i.test(t)) {
      return [DIV, '👑 *OWNER CONSOLE*', '_Galaxy Subz × Zayron_', DIV, '',
        '🛒 *SELL*',
        '• *menu* — guided sell (pick → qty → deliver)',
        '• *sell <id>* — sell one unit of a plan',
        '• *addstock <id>* — add stock, then one unit per line',
        '',
        '📦 *CATALOGUE*',
        '• *find [name]* — browse products + prices',
        '• *plans <id|name>* — plans + prices of a product',
        '• *stock [name]* — own-stock availability',
        '• *price <product> [plan] [country]* — what a country pays',
        '',
        '📺 *IPTV*',
        '• *library [name]* — panels + their counts',
        '• *autoupdate [hours]* — view/set library refresh',
        '',
        '📊 *ORDERS*',
        '• *orders* — today totals + latest',
        '• *order <no>* — full order detail',
        '',
        DIV,
        'Type *cancel* anytime · Owner-only'].join(NL);
    }
    try {
      if (/^(library|lib|libs)\b/i.test(t)) {
        const nf = function(n){ return Number(n||0).toLocaleString('en-US'); };
        const q = t.replace(/^(library|lib|libs)\s*/i, '').trim();
        if (!q) {
          const rows = (await pool.query("SELECT p.name, p.slug, l.live_count, l.vod_count, l.series_count, l.raw_live, l.raw_vod, l.raw_series FROM products p JOIN categories c ON c.id=p.category_id LEFT JOIN iptv_library l ON l.server_key=p.slug WHERE c.slug='iptv' AND p.active AND NOT p.hidden ORDER BY p.name")).rows;
          if (!rows.length) return frame('📺 *IPTV LIBRARIES*', ['No IPTV products found.']);
          const lines = rows.map(function(r){ var lv=(+r.raw_live>0?r.raw_live:r.live_count)||0, vd=(+r.raw_vod>0?r.raw_vod:r.vod_count)||0, sr=(+r.raw_series>0?r.raw_series:r.series_count)||0; var has=(lv||vd||sr); return '• *' + r.name + '*' + (has ? (NL + '   ' + nf(lv) + ' Live · ' + nf(vd) + ' Movies · ' + nf(sr) + ' Series') : (NL + '   _(library not pulled yet)_')); });
          return frame('📺 *IPTV LIBRARIES*', lines.concat(['', 'Details:  *library <name>*  (e.g. library opplex)']));
        }
        const prow = (await pool.query("SELECT p.id, p.name, p.slug FROM products p JOIN categories c ON c.id=p.category_id WHERE c.slug='iptv' AND (p.name ILIKE $1 OR p.slug ILIKE $1) ORDER BY (p.slug ILIKE $1) DESC, p.name LIMIT 1", ['%' + q + '%'])).rows[0];
        if (!prow) return '⚠️ No IPTV matching "' + q + '". Send *library* for the full list.';
        const lib = (await pool.query("SELECT live_count, vod_count, series_count, episode_count, raw_live, raw_vod, raw_series, to_char(updated_at,'Mon DD, HH24:MI') u FROM iptv_library WHERE server_key=$1", [prow.slug])).rows[0];
        const pls = (await pool.query("SELECT label, price_pkr, price_usd FROM product_plans WHERE product_id=$1 ORDER BY sort, id", [prow.id])).rows;
        const L = [];
        if (lib) {
          var lv=(+lib.raw_live>0?lib.raw_live:lib.live_count)||0, vd=(+lib.raw_vod>0?lib.raw_vod:lib.vod_count)||0, sr=(+lib.raw_series>0?lib.raw_series:lib.series_count)||0;
          L.push('📡 Live TV:  ' + nf(lv)); L.push('🎬 Movies:   ' + nf(vd)); L.push('📺 Series:   ' + nf(sr));
          if (lib.episode_count) L.push('🎞️ Episodes: ' + nf(lib.episode_count));
          if (lib.u) L.push('🕒 Updated:  ' + lib.u);
        } else { L.push('_(library not pulled yet)_'); }
        L.push('');
        if (pls.length) {
          L.push('*Plans & prices*');
          pls.forEach(function(p){ L.push('• ' + p.label + ' — ' + money(p.price_pkr, p.price_usd)); });
        } else { L.push('_(no plans set)_'); }
        return frame('📺 *' + prow.name + '*', L);
      }
      if (/^(autoupdate|refresh)\b/i.test(t)) {
        const arg = t.replace(/^(autoupdate|refresh)\s*/i, '').trim();
        if (arg) {
          let h = parseFloat(arg); if (!(h > 0)) return 'Usage: *autoupdate <hours>*   e.g. autoupdate 8';
          if (h < 1) h = 1; if (h > 240) h = 240; h = Math.round(h * 10) / 10;
          await pool.query("INSERT INTO wa_settings(key,value) VALUES('iptv_refresh_hours',$1) ON CONFLICT(key) DO UPDATE SET value=$1, updated_at=now()", [String(h)]);
          return frame('🔄 *AUTO-UPDATE*', ['✅ Set: every *' + h + ' hours*.', 'Server engine + phone agent both follow this.']);
        }
        const cur = (await pool.query("SELECT value FROM wa_settings WHERE key='iptv_refresh_hours'")).rows[0];
        const hv = cur ? parseFloat(cur.value) : 12;
        return frame('🔄 *AUTO-UPDATE*', ['Currently every *' + (hv > 0 ? hv : 12) + ' hours*.', '', 'Change it:  *autoupdate <hours>*  (e.g. autoupdate 8)']);
      }
      if (/^stock\b/i.test(t)) {
        const q = t.replace(/^stock\s*/i, '').trim(); const args = q ? ['%' + q + '%'] : [];
        const rows = (await pool.query('SELECT pl.id, pr.name AS pn, pl.label, (SELECT count(*)::int FROM inventory_items i WHERE i.plan_id=pl.id AND i.status=\'available\') AS avail, (SELECT count(*)::int FROM inventory_items i WHERE i.plan_id=pl.id AND i.status=\'held\') AS held FROM product_plans pl JOIN products pr ON pr.id=pl.product_id WHERE pl.source=\'inventory\'' + (q ? ' AND (pr.name ILIKE $1 OR pl.label ILIKE $1)' : '') + ' ORDER BY pr.name, pl.sort, pl.id LIMIT 80', args)).rows;
        if (!rows.length) return frame('📦 *OWN STOCK*', ['No own-stock plans' + (q ? (' matching "' + q + '"') : '') + '.']);
        const lines = rows.map(function (r) { return '• *[' + r.id + ']* ' + r.pn + ' — ' + r.label + NL + '   ✅ ' + r.avail + ' available' + (r.held ? (' · ⏳ ' + r.held + ' held') : ''); });
        return frame('📦 *OWN STOCK*', lines.concat(['', 'Add:  *addstock <id>*  then one unit per line.']));
      }
      if (/^(orders|sales)\b/i.test(t)) {
        const tot = (await pool.query("SELECT count(*)::int n, count(*) FILTER (WHERE status='delivered')::int d, count(*) FILTER (WHERE status IN ('pending','verifying','delivering'))::int p FROM orders WHERE (created_at AT TIME ZONE 'Asia/Karachi')::date = (now() AT TIME ZONE 'Asia/Karachi')::date")).rows[0];
        const last = (await pool.query('SELECT order_no, product_name, status FROM orders ORDER BY id DESC LIMIT 6')).rows;
        const _ic = function(st){ return st==='delivered'?'✅':((st==='failed'||st==='cancelled')?'❌':'⏳'); };
        const ll = last.map(function (o) { return _ic(o.status) + ' ' + o.order_no + ' — ' + (o.product_name || ''); });
        return frame('📊 *TODAY* · galaxyzayron.store', ['🧾 Orders:  *' + tot.n + '*', '✅ Delivered:  *' + tot.d + '*', '⏳ Pending:  *' + tot.p + '*', '', '*Recent*'].concat(ll));
      }
      if (/^order\b/i.test(t)) {
        const raw = t.replace(/^order\s*/i, '').trim(); if (!raw) return 'Usage: *order <order_no>*';
        const digits = raw.replace(/[^0-9]/g, '');
        const o = (await pool.query('SELECT order_no, product_name, plan_label, status, email, whatsapp, delivered_at FROM orders WHERE order_no ILIKE $1 OR order_no ILIKE $2 ORDER BY id DESC LIMIT 1', [raw, '%' + digits])).rows[0];
        if (!o) return '⚠️ No order found for "' + raw + '".';
        const _ic = (o.status==='delivered'?'✅':((o.status==='failed'||o.status==='cancelled')?'❌':'⏳'));
        const L = ['📦 *' + (o.product_name || '') + '*' + (o.plan_label ? (NL + '    ' + o.plan_label) : ''), '', _ic + ' Status:  *' + o.status + '*'];
        if (o.whatsapp) L.push('📱 WhatsApp:  ' + o.whatsapp);
        if (o.email) L.push('✉️ Email:  ' + o.email);
        if (o.delivered_at) L.push('📅 Delivered:  ' + fmtDate(o.delivered_at));
        return frame('🧾 *' + o.order_no + '*', L);
      }
      if (/^addstock\b/i.test(t)) {
        const mm = t.match(/^addstock\s+(\d+)([\s\S]*)$/i);
        if (!mm) return 'Usage: *addstock <planId>* then one unit per line.';
        const planId = parseInt(mm[1], 10);
        const pl = (await pool.query("SELECT pl.id, pr.name AS pn, pl.label FROM product_plans pl JOIN products pr ON pr.id=pl.product_id WHERE pl.id=$1 AND pl.source='inventory'", [planId])).rows[0];
        if (!pl) return '⚠️ Plan #' + planId + ' is not an own-stock plan. Send *stock* to see IDs.';
        const units = mm[2].split('\n').map(function (x) { return x.trim(); }).filter(Boolean);
        if (!units.length) return ['Send it like:', '', '*addstock ' + planId + '*', 'email:password', 'email:password', '', '_(one unit per line)_'].join(NL);
        let added = 0;
        for (const u of units.slice(0, 500)) {
          const ref = (u.match(/[^\s,|;]+@[^\s,|;]+\.[^\s,|;]+/) || [null])[0];
          try { await pool.query("INSERT INTO inventory_items(plan_id, payload, fields, account_ref, status) VALUES($1,$2,$3,$4,'available')", [planId, u, '{}', ref]); added++; } catch (e) {}
        }
        return frame('📦 *STOCK ADDED*', ['✅ Added *' + added + '* unit(s) to:', '*[' + planId + ']* ' + pl.pn + ' — ' + pl.label]);
      }
      if (t.toLowerCase()==='price' || t.toLowerCase().indexOf('price ')===0) {
        const rest=t.slice(5).trim();
        if(!rest) return ['Usage: *price <product> [plan] [country]*','e.g. price netflix 1month GB'].join(NL);
        let parts=rest.split(' ').filter(Boolean); let country='US'; const lt=parts[parts.length-1];
        if(parts.length>=2 && lt.length===2 && isNaN(Number(lt))) country=parts.pop().toUpperCase();
        const product=parts.shift()||''; const planQ=parts.join(' ');
        const prow=(await pool.query("SELECT id,name FROM products WHERE slug=$1 OR name ILIKE $2 OR slug ILIKE $2 ORDER BY (slug=$1) DESC, id LIMIT 1",[product.toLowerCase(),'%'+product+'%'])).rows[0];
        if(!prow) return '⚠️ No product matching "'+product+'".';
        let plans=(await pool.query("SELECT label,price_pkr,price_usd FROM product_plans WHERE product_id=$1 ORDER BY sort,id",[prow.id])).rows;
        if(planQ){ const pq=planQ.toLowerCase().split(' ').join(''); plans=plans.filter(function(p){return String(p.label||'').toLowerCase().split(' ').join('').indexOf(pq)>=0;}); }
        if(!plans.length) return '⚠️ No plan matching "'+planQ+'" in '+prow.name+'.';
        const pricing=require('../lib/gsz_pricing'); let buf=0;
        try{ const _b=(await pool.query("SELECT value FROM wa_settings WHERE key='price_buffer_pct'")).rows[0]; buf=_b?(parseFloat(_b.value)||0):0; }catch(e){}
        const _R=await pricing.rates(false); const upp=(_R&&_R.PKR)?(1/_R.PKR):0;
        const L=[];
        for(const pl of plans.slice(0,12)){
          const pkr=Number(pl.price_pkr||0); const usdBase=Number(pl.price_usd||0)>0?Number(pl.price_usd):+(pkr*upp).toFixed(2);
          let shown,loc='';
          if(country==='PK'){ shown='Rs '+Math.round(pkr).toLocaleString('en-US'); }
          else { shown='$'+usdBase.toFixed(2); try{ const q2=await pricing.resolve({price_pkr:pkr,price_usd:Number(pl.price_usd||0)},country,{bufferPct:buf}); if(q2&&q2.currency&&q2.currency!=='USD') loc=' (local: '+q2.display+')'; }catch(e){} }
          L.push('• *'+pl.label+'*');
          L.push('   Sees: '+shown+loc);
          L.push('   Pays: Rs '+Math.round(pkr).toLocaleString('en-US')+' (bank) or $'+usdBase.toFixed(2)+' (Binance)');
          if(Number(pl.price_usd||0)<=0) L.push('   ⚠ no $ set — live conversion');
          L.push('');
        }
        if(L[L.length-1]==='') L.pop();
        return frame('💱 *'+prow.name+'* — '+country+(buf?(' _(buffer '+buf+'%)_'):''), L);
      }
      if (/^(find|search|products|list)\b/i.test(t)) {
        const q = t.replace(/^(find|search|products|list)\s*/i, '').trim(); const args = q ? ['%' + q + '%'] : [];
        const rows = (await pool.query("SELECT p.id, p.name, (SELECT count(*) FROM product_plans pl WHERE pl.product_id=p.id)::int AS plans, (SELECT min(price_pkr) FROM product_plans pl WHERE pl.product_id=p.id) AS minpk, (SELECT min(price_usd) FROM product_plans pl WHERE pl.product_id=p.id AND price_usd>0) AS minusd FROM products p" + (q ? " WHERE p.name ILIKE $1 OR p.slug ILIKE $1" : "") + " ORDER BY p.name LIMIT 60", args)).rows;
        if (!rows.length) return frame('🛍️ *PRODUCTS*', ['No products' + (q ? (' matching "' + q + '"') : '') + '.']);
        const lines = rows.map(function (r) { var pp = (r.minpk != null) ? ('Rs ' + Math.round(r.minpk)) : ''; if (r.minusd) pp += (pp ? ' / ' : '') + '$' + Number(r.minusd).toFixed(2); return '• *[' + r.id + ']* ' + r.name + (pp ? (' — from ' + pp) : '') + ' · ' + r.plans + ' plan(s)'; });
        return frame('🛍️ *PRODUCTS*' + (q ? ' — "' + q + '"' : ''), lines.concat(['', 'Plans + prices:  *plans <id or name>*']));
      }
      if (/^(plans|product|view)\b/i.test(t)) {
        const q = t.replace(/^(plans|product|view)\s*/i, '').trim(); if (!q) return 'Usage: *plans <product id or name>*';
        const byId = /^\d+$/.test(q);
        const prow = (await pool.query(byId ? "SELECT id,name FROM products WHERE id=$1 LIMIT 1" : "SELECT id,name FROM products WHERE name ILIKE $1 OR slug ILIKE $1 ORDER BY name LIMIT 1", [byId ? parseInt(q, 10) : ('%' + q + '%')])).rows[0];
        if (!prow) return '⚠️ No product found for "' + q + '".';
        const pls = (await pool.query("SELECT pl.id, pl.label, pl.price_pkr, pl.price_usd, pl.source, (SELECT count(*)::int FROM inventory_items i WHERE i.plan_id=pl.id AND i.status='available') AS avail FROM product_plans pl WHERE pl.product_id=$1 ORDER BY pl.sort, pl.id", [prow.id])).rows;
        if (!pls.length) return '⚠️ ' + prow.name + ' has no plans.';
        const lines = pls.map(function (p) { var tag = (p.source === 'inventory') ? (' · ' + p.avail + ' in stock') : (p.source === 'portal' ? ' · portal' : (p.source === 'bot' ? ' · bot' : (p.source ? (' · ' + p.source) : ''))); return '• *[' + p.id + ']* ' + p.label + ' — ' + money(p.price_pkr, p.price_usd) + tag; });
        return frame('🧩 *' + prow.name + '*', lines.concat(['', 'Sell 1 unit (own-stock):  *sell <planId>*']));
      }
      if (/^(sell|take)\b/i.test(t)) {
        const planId = parseInt(t.replace(/^(sell|take)\s*/i, '').replace(/[^0-9]/g, ''), 10);
        if (!planId) return 'Usage: *sell <planId>*  (find IDs with:  *plans <product>*  or  *stock*)';
        const pl = (await pool.query("SELECT pl.id, pr.name AS pn, pl.label, pl.price_pkr, pl.price_usd, COALESCE(pl.warranty, pr.warranty) AS warranty, COALESCE(NULLIF(pl.delivery_instructions,''), NULLIF(pl.product_note,''), NULLIF(pr.instructions,''), NULLIF(pr.note,'')) AS instructions FROM product_plans pl JOIN products pr ON pr.id=pl.product_id WHERE pl.id=$1 AND pl.source='inventory'", [planId])).rows[0];
        if (!pl) return '⚠️ Plan #' + planId + ' is not an own-stock plan. Send *stock* to see sellable IDs.';
        const ref = 'GSZ-M-' + Math.random().toString(36).slice(2, 7).toUpperCase();
        const got = (await pool.query("UPDATE inventory_items SET status='delivered', order_no=$1, delivered_at=now() WHERE id=(SELECT id FROM inventory_items WHERE plan_id=$2 AND status='available' ORDER BY id LIMIT 1 FOR UPDATE SKIP LOCKED) RETURNING id, payload", [ref, planId])).rows[0];
        if (!got) return '⚠️ Out of stock — no available unit for *[' + planId + ']* ' + pl.pn + ' — ' + pl.label + '.';
        const left = (await pool.query("SELECT count(*)::int n FROM inventory_items WHERE plan_id=$1 AND status='available'", [planId])).rows[0].n;
        return deliveryCard({ product: (pl.pn + ' ' + pl.label).trim(), orderNo: ref, date: fmtDate(), warranty: pl.warranty, instructions: pl.instructions, payload: got.payload }) + ownerFooter(left);
      }
    } catch (e) { return '⚠️ Command error: ' + e.message; }
    return '👑 Not a known command. Send *help* for the list.';
  }
FN

cat > "$T/applier.js" <<'APPLY'
'use strict';
// Patches routes/whatsapp.js: premium owner console + owner-first routing + site-aware verify replies.
// argv[2] = target whatsapp.js ; argv[3] = file holding the new ownerCommand function text.
const fs = require('fs');
const FILE = process.argv[2];
const FNFILE = process.argv[3];
let s = fs.readFileSync(FILE, 'utf8');
const NEWFN = fs.readFileSync(FNFILE, 'utf8').replace(/\n$/, '');

function must(cond, msg) { if (!cond) { console.error('ABORT: ' + msg); process.exit(5); } }
function once(str, label) { const n = s.split(str).length - 1; must(n === 1, label + ' matched x' + n); }

// ---- E2: replace the whole ownerCommand function (slice between START and END) ----
const START = '  async function ownerCommand(text) {';
const END = '  async function audit(event, f) {';
{
  const i = s.indexOf(START), j = s.indexOf(END);
  must(i >= 0, 'ownerCommand START not found');
  must(j > i, 'audit END not found or precedes START');
  must(s.indexOf(START, i + 1) === -1, 'ownerCommand START not unique');
  must(s.indexOf(END, j + 1) === -1, 'audit END not unique');
  s = s.slice(0, i) + NEWFN + '\n' + s.slice(j);
}

// ---- E3: owner-first routing (move owner block before the verification-code matcher) ----
const E3_OLD = [
  "    const m = (text.match(/VERIFY\\s+([A-Z0-9-]{4,})/i) || text.match(/\\b(GX-[A-Z0-9]{3,})\\b/i) || text.match(/\\b(\\d{4,8})\\b/));",
  "    if (!m) {",
  "      /*ownerCmds*/ try {",
  "        const _od = String(parts.phone || (parts.pnJid ? String(parts.pnJid).split('@')[0] : '')).replace(/[^0-9]/g, '');",
  "        const _owners = String(s.wa_owner_numbers || '').split(/[,\\s]+/).map(function (x) { return x.replace(/[^0-9]/g, ''); }).filter(function (x) { return x.length >= 7; });",
  "        if (_od && _owners.some(function (o) { return o.slice(-10) === _od.slice(-10); })) {",
  "          const _or = await ownerCommand(text);",
  "          if (_or) return res.json({ ok: true, action: 'OWNER', reply: _or });",
  "        }",
  "      } catch (e) {}"
].join('\n');
const E3_NEW = [
  "    /*ownerFirst*/ try {",
  "      const _od = String(parts.phone || (parts.pnJid ? String(parts.pnJid).split('@')[0] : '')).replace(/[^0-9]/g, '');",
  "      const _owners = String(s.wa_owner_numbers || '').split(/[,\\s]+/).map(function (x) { return x.replace(/[^0-9]/g, ''); }).filter(function (x) { return x.length >= 7; });",
  "      if (_od && _owners.some(function (o) { return o.slice(-10) === _od.slice(-10); })) {",
  "        const _or = await ownerCommand(text);",
  "        if (_or) return res.json({ ok: true, action: 'OWNER', reply: _or });",
  "      }",
  "    } catch (e) {}",
  "    const m = (text.match(/VERIFY\\s+([A-Z0-9-]{4,})/i) || text.match(/\\b(GX-[A-Z0-9]{3,})\\b/i) || text.match(/\\b(\\d{4,8})\\b/));",
  "    if (!m) {"
].join('\n');
once(E3_OLD, 'E3 owner-first'); s = s.split(E3_OLD).join(E3_NEW);

// ---- E1: add siteUrlFor helper right after settings() ----
const E1_OLD = "  async function settings() { const r = await pool.query('SELECT key,value FROM wa_settings'); const o = {}; r.rows.forEach(x => o[x.key] = x.value); return o; }";
const E1_NEW = E1_OLD + "\n  async function siteUrlFor(parts, s) { let u = String(s.site_base_url || 'galaxyzayron.store').replace(/^https?:\\/\\//, '').replace(/\\/+$/, ''); try { const _d = String((parts && parts.phone) || (parts && parts.pnJid ? String(parts.pnJid).split('@')[0] : '')).replace(/[^0-9]/g, ''); if (_d && _d.length >= 7) { const _isGsz = (await pool.query(\"SELECT 1 FROM customers WHERE right(regexp_replace(COALESCE(wa_number,''),'[^0-9]','','g'),10)=right($1,10) LIMIT 1\", [_d])).rows[0]; if (!_isGsz) u = s.sister_site_url || 'zayron.tv'; } } catch (e) {} return u; }";
once(E1_OLD, 'E1 settings()'); s = s.split(E1_OLD).join(E1_NEW);

// ---- E4: compute _su inside the code-matched branch ----
const E4_OLD = "      await c.query('BEGIN');\n      const sess = (await c.query(\"SELECT * FROM whatsapp_verification_sessions WHERE display_code=$1 AND status='PENDING' FOR UPDATE\"";
const E4_NEW = "      await c.query('BEGIN');\n      const _su = await siteUrlFor(parts, s);\n      const sess = (await c.query(\"SELECT * FROM whatsapp_verification_sessions WHERE display_code=$1 AND status='PENDING' FOR UPDATE\"";
once(E4_OLD, 'E4 _su insert'); s = s.split(E4_OLD).join(E4_NEW);

// ---- E5..E8: site-aware verify replies ----
const subs = [
  ["['This verification code is invalid or already used.','','Please start again from your account:','https://galaxyzayron.store/account']",
   "['This verification code is invalid or already used.','','Please start again from your account:','https://' + _su + '/account']", "E5 NO_SESSION"],
  ["['This verification code has expired.','','Please request a fresh code from your account:','https://galaxyzayron.store/account']",
   "['This verification code has expired.','','Please request a fresh code from your account:','https://' + _su + '/account']", "E6 EXPIRED"],
  ["['This WhatsApp is already linked to another account.','','If this is you, please contact support:','🌐 galaxyzayron.store']",
   "['This WhatsApp is already linked to another account.','','If this is you, please contact support:','🌐 ' + _su]", "E7 LINKED"],
  ["['Your account already has a verified WhatsApp.','','Use \"Change WhatsApp\" on the site to switch numbers:','https://galaxyzayron.store/account']",
   "['Your account already has a verified WhatsApp.','','Use \"Change WhatsApp\" on the site to switch numbers:','https://' + _su + '/account']", "E8 HAS_WA"]
];
for (const sub of subs) { once(sub[0], sub[2]); s = s.split(sub[0]).join(sub[1]); }

fs.writeFileSync(FILE, s);
console.log('PATCHED OK');
APPLY

node "$T/applier.js" "$F" "$T/ownerCommand.new.js" || { echo "patch aborted — nothing changed"; revert; rm -rf "$T"; exit 1; }
rm -rf "$T"
node --check "$F" || { echo "syntax error — reverting"; revert; exit 1; }
pm2 restart gsz >/dev/null 2>&1 || pm2 restart gsz
HC=000
for i in $(seq 1 15); do sleep 1; HC=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${PORT}/" 2>/dev/null || echo 000); [ "$HC" = "200" ] && break; done
echo "gsz / http=${HC}"
[ "$HC" = "200" ] || { echo "gsz not serving 200 — reverting"; revert; exit 1; }
echo "DONE: premium owner console is live. Backup at $B"
echo "Test from your owner WhatsApp (923193459191): send  help  ·  orders  ·  stock  ·  sell <id>  ·  order <no>"
