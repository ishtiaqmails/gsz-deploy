#!/usr/bin/env bash
# diagZayronBuyFlow.sh — READ-ONLY. zayron product-page BUY flow: how plans render, whether a
# Family/Adult version is selectable, and how plan_label + content_type reach the order. Last piece
# needed to wire the new editor's "Offer Adult" toggle end-to-end. No writes.
set +e
cd /opt/zayron 2>/dev/null || { echo "no /opt/zayron"; exit 0; }
echo "===== product page (server.js): plan picker + version (family/adult) ====="
grep -nE "content_type|contentType|version|family|adult|plan_label|server_plans|data-plan|buyPlan|checkout" server.js 2>/dev/null | grep -ivE "node_modules|accent-color" | head -40
echo; echo "===== checkout (routes/checkout.js): how the order records plan + content_type ====="
grep -nE "content_type|contentType|plan_label|version|duration_days|server_plans|plan_price|renew_username" routes/checkout.js 2>/dev/null | grep -ivE "node_modules" | head -30
echo; echo "===== any product-page version/content selector markup ====="
grep -nE "Family|Adult|18\+|content.?type|version" server.js routes/checkout.js 2>/dev/null | grep -ivE "node_modules" | head -20
echo "================ END ================"
