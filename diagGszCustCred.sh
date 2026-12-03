#!/usr/bin/env bash
# diagGszCustCred.sh — READ-ONLY. How does the CUSTOMER path render own-inventory credentials?
# Shows: where delivered_credentials is set for inventory, how the customer WhatsApp delivery
# composes the login, and how the on-site /credentials page + hub render it. No writes.
set +e
G=/opt/gsz; cd "$G"
echo "================ CUSTOMER CREDENTIAL RENDER RECON (read-only) ================"

echo; echo "===== 1) delivered_credentials set for own-inventory (checkout/deliver) ====="
grep -rnE "delivered_credentials|\.payload|inventory_items.*status='delivered'|source *=* *'inventory'" routes/checkout.js lib/deliver.js routes/account.js 2>/dev/null | head -30

echo; echo "===== 2) customer WhatsApp delivery — does it use deliveryMsg.compose? how are fields/details built? ====="
grep -rnE "deliveryMsg|compose\(|fields *=|details *:|details *=|credentials:|delivered_credentials" routes/checkout.js lib/deliver.js 2>/dev/null | head -30
echo "-- lib/deliveryMsg.js present? --"; ls -la lib/deliveryMsg.js 2>/dev/null

echo; echo "===== 3) the /account/order/:no/credentials page route + render ====="
F=routes/account.js
LN=$(grep -nE "/credentials|order/:[a-z]+/credentials|delivered_credentials" "$F" 2>/dev/null | head -1 | cut -d: -f1)
[ -n "$LN" ] && sed -n "$((LN>3?LN-3:1)),$((LN+45))p" "$F"
echo "-- credentials EJS view(s) --"
grep -rlnE "delivered_credentials|credentials" views 2>/dev/null | grep -iE "cred|order" | head
grep -rnE "delivered_credentials|<pre|credentials" views/*cred* views/*order* 2>/dev/null | head -20

echo; echo "===== 4) hub 'My Purchases' credential render (cttools) ====="
grep -rnE "delivered_credentials|credentials|renderCred|<pre|tr-raw" routes/*.js views/hub* views/acc* 2>/dev/null | grep -iE "cred" | head -20

echo; echo "===== 5) is renderCreds reusable? (just-added owner helper) ====="
grep -nE "renderCreds" routes/whatsapp.js 2>/dev/null | head
echo; echo "================ END ================"
