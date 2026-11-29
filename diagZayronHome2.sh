#!/usr/bin/env bash
# diagZayronHome2 — READ-ONLY. Dumps the home-page BODY HTML + the card/trial render JS (the parts with
# copy, claims and the trial button). Skips the CSS (colors/theme stay untouched). Changes nothing.
set +e
H=/opt/zayron/views/site-template.html
echo "############ BODY HTML (1444-1762) ############"
sed -n '1444,1762p' "$H" 2>/dev/null
echo
echo "############ RENDER + TRIAL JS (1940-2270) ############"
sed -n '1940,2270p' "$H" 2>/dev/null
