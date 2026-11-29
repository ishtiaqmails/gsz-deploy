#!/usr/bin/env bash
# stepZayronHomeFixes — apply the agreed home-page changes to zayron.tv (views/site-template.html):
#  players heading+subtitle, remove the "Not sure which server?" trial band + "Compare servers" link,
#  trial-button sync (Get Free Trial / No Free Trial Available), honest "selected servers" copy, drop dead #hfind.
#  NO visual redesign. Backup + all-or-nothing anchored patch (aborts untouched on any miss) + structure sanity
#  + pm2 restart zayron + health 200 + auto-revert.
set -e
Z=/opt/zayron; cd "$Z"
ZPORT=$(grep -E '^PORT=' .env 2>/dev/null | head -1 | cut -d= -f2 | tr -d ' "'\''' ); ZPORT=${ZPORT:-3500}
F="$Z/views/site-template.html"
TS=$(date +%s); B="$Z/.retired/$TS"; mkdir -p "$B"; cp "$F" "$B/site-template.html"
revert(){ cp "$B/site-template.html" "$F"; pm2 restart zayron >/dev/null 2>&1 || true; }
T="$(mktemp -d)"
echo "newline check: CR bytes=$(tr -cd '\r' < "$F" | wc -c)"

cat > "$T/home_applier.js" <<'APPLY'
'use strict';
// Reworks zayron.tv home (views/site-template.html): player copy, trial-button sync + honest trial copy,
// remove the trial CTA band / compare link / dead #hfind block. All-or-nothing: aborts untouched on any miss.
const fs = require('fs');
const F = process.argv[2];
let s = fs.readFileSync(F, 'utf8');
function must(c, m) { if (!c) { console.error('ABORT: ' + m); process.exit(5); } }
function rep(oldStr, newStr, label) {
  const n = s.split(oldStr).length - 1;
  must(n === 1, label + ' matched x' + n + ' (expected 1)');
  s = s.split(oldStr).join(newStr);
}
function cutSection(startTag, label) {
  const i = s.indexOf(startTag);
  must(i >= 0, label + ' start not found');
  must(s.indexOf(startTag, i + 1) === -1, label + ' start not unique');
  const close = s.indexOf('</section>', i);
  must(close >= 0, label + ' close not found');
  const end = close + '</section>'.length;
  // also swallow one trailing newline if present
  const tail = (s[end] === '\n') ? end + 1 : end;
  s = s.slice(0, i) + s.slice(tail);
}

// E1 — players heading
rep('<h2>And the app to play it on</h2>',
    '<h2>Looking for Premium IPTV Player Activation?</h2>', 'E1 players h2');
// E2 — players subtitle
rep('A line needs a player. If your device didn&rsquo;t come with one you like, we activate these the same day.',
    'We have almost all the premium IPTV players you&rsquo;re looking for &mdash; activated the same day on your device.', 'E2 players sub');
// E4 — remove Compare link
rep('<div class="more"><a class="btn ghost" href="/compare">&#9878;&#65039; Compare servers side by side</a></div>',
    '', 'E4 compare link');
// E5 — trial button: no-trial -> "No Free Trial Available"
rep("(o.trialCta?'<span class=\"try planscta\" data-ztrial=\"direct\" data-slug=\"'+((o.href||'').split('/').pop())+'\">Get Free Trial</span>':'')",
    "(o.trialCta?'<span class=\"try planscta\" data-ztrial=\"direct\" data-slug=\"'+((o.href||'').split('/').pop())+'\">Get Free Trial</span>':'<span class=\"try no\">No Free Trial Available</span>')", 'E5 trial planscta');
// E6 — collapsed card right label
rep("rightHtml: s.trial ? '' : '<span class=\"try no\">No free trial</span>'",
    "rightHtml: s.trial ? '' : '<span class=\"try no\">No Free Trial Available</span>'", 'E6 rightHtml');
// E7 — strip honest
rep('Free trial on every server &middot; <b>no card',
    'Free trials available on selected servers &middot; <b>no card', 'E7 strip');
// E8 — hero subtitle honest
rep('A free trial on every server, set up by hand',
    'A free trial on selected servers, set up by hand', 'E8 hero sub');
// E9 — promo card honest
rep('<div class="pr-s">Free trial on any server</div>',
    '<div class="pr-s">Free trial on selected servers</div>', 'E9 promo');
// E10 — matcher note honest
rep('Only a trial on your own line proves it &mdash; both come with one free.',
    'Only a trial on your own line proves it.', 'E10 matcher');
// E11 — twitter meta honest
rep('Free trial on every server, set up by hand on WhatsApp.',
    'Free trials on selected servers, set up by hand on WhatsApp.', 'E11 meta');
// E12 — FAQ structured data honest (SEO)
rep('Yes. Every IPTV server on Zayron comes with a free trial so you can test picture quality and stability on your own connection before you pay.',
    'Yes. Most of our IPTV servers come with a free trial so you can test picture quality and stability on your own connection before you pay.', 'E12 faq jsonld');
// E3 — remove the trial CTA band
cutSection('<section class="wrap rev" id="trial">', 'E3 trial band');
// E13 — remove the dead hidden #hfind block
cutSection('<section class="wrap hfind" id="hfind"', 'E13 hfind');

fs.writeFileSync(F, s);
console.log('home PATCHED OK — 13 edits applied');
APPLY
node "$T/home_applier.js" "$F" || { echo "patch aborted — nothing changed"; revert; rm -rf "$T"; exit 1; }
rm -rf "$T"

# structure sanity — the page must still have its anchors + the new states
ok=1
for mark in '<!--ZAYRON_DATA-->' 'id="servers"' 'id="players"' '</footer>' 'Looking for Premium IPTV Player Activation' 'No Free Trial Available'; do
  grep -q "$mark" "$F" || { echo "MISSING after patch: $mark"; ok=0; }
done
grep -q 'on every server' "$F" && { echo "STILL has 'on every server'"; ok=0; }
grep -q 'Compare servers side by side' "$F" && { echo "STILL has compare link"; ok=0; }
[ "$ok" = "1" ] || { echo "sanity failed — reverting"; revert; exit 1; }

pm2 restart zayron >/dev/null 2>&1 || pm2 restart zayron
HC=000
for i in $(seq 1 15); do sleep 1; HC=$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${ZPORT}/" 2>/dev/null || echo 000); [ "$HC" = "200" ] && break; done
echo "zayron / http=${HC}"
[ "$HC" = "200" ] || { echo "zayron not serving 200 — reverting"; revert; exit 1; }
echo "DONE: home-page changes live. Backup at $B"
echo "To undo:  cp $B/site-template.html $F && pm2 restart zayron"
