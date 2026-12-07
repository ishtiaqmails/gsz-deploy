#!/usr/bin/env bash
# diagAdminEditors.sh — READ-ONLY. See how each admin edits an IPTV product's PLANS + bot mapping:
# GSZ (/opt/gsz, the clean editor to replicate) and zayron (/opt/zayron, the confusing one to replace).
# Captures routes + views + data model so the zayron editor can be rebuilt to match GSZ. No writes.
set +e

echo "################ ZAYRON /opt/zayron (server + plans editor to REPLACE) ################"
cd /opt/zayron 2>/dev/null
echo "-- admin route files --"; ls routes/ 2>/dev/null | grep -iE "admin|server"
echo; echo "-- anchors in routes/admin.js --"
grep -nE "server_plans|/server|addPlan|plan.?row|planRow|bot_sku|Bot product|/admin/server" routes/admin.js 2>/dev/null | head -45
echo; echo "-- server add/edit FORM + plan UI region --"
LN=$(grep -nE "server_plans|Bot product|bot_sku" routes/admin.js 2>/dev/null | head -1 | cut -d: -f1); [ -n "$LN" ] && sed -n "$((LN>10?LN-10:1)),$((LN+75))p" routes/admin.js
echo; echo "-- server SAVE handler (where server_plans rows are written) --"
LS=$(grep -nE "INSERT INTO server_plans|DELETE FROM server_plans|UPDATE server_plans|server_plans" routes/admin.js 2>/dev/null | head -1 | cut -d: -f1); [ -n "$LS" ] && sed -n "$((LS>6?LS-6:1)),$((LS+40))p" routes/admin.js

echo; echo "################ GSZ /opt/gsz (product add/edit editor to REPLICATE) ################"
cd /opt/gsz 2>/dev/null
echo "-- admin route + view files --"; ls routes/ 2>/dev/null | grep -iE "admin|product|map"; echo "views:"; ls views/admin 2>/dev/null | grep -iE "product|map|plan"
echo; echo "-- anchors (product plans / bot mapping / plan_key / iptv) --"
grep -rnE "product_plans|/admin/products|/admin/mapping|plan_key|bot_sku|delivery_type|durations|source.*(bot|inventory|manual)" routes/*.js 2>/dev/null | grep -ivE "node_modules" | head -45
echo; echo "-- product editor VIEW: plan + bot-mapping section --"
PF=$(grep -rlE "plan_key|product_plans|bot_sku|bot_map" views/admin/*.ejs 2>/dev/null | head -1); echo "view file: $PF"
[ -n "$PF" ] && grep -nE "plan|bot_sku|map|duration|price|type|source" "$PF" 2>/dev/null | head -45
echo; echo "-- how GSZ loads bot plans into the editor (getProducts / botsync / plans) --"
grep -rnE "getProducts|botsync|bot_plans|\.plans|durations|iptv.*plan" routes/*.js lib/*.js 2>/dev/null | grep -ivE "node_modules" | grep -iE "plan|product" | head -25
echo "################ END ################"
