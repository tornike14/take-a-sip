#!/bin/bash
# How many people use Take a Sip, from the daily pings in Cloudflare D1. Days are UTC.
set -euo pipefail
cd "$(dirname "$0")"
q() { npx -y wrangler@latest d1 execute takeasip --remote --json --command "$1" 2>/dev/null \
      | python3 -c 'import json,sys
rows=json.load(sys.stdin)[0]["results"]
if not rows: print("  (none yet)")
for r in rows: print("  " + "  ".join(str(v) for v in r.values()))'; }
echo "Downloads (DMG, from the website)"
q "SELECT 'downloads ever' AS k, COUNT(*) FROM downloads
   UNION ALL SELECT 'today', COUNT(*) FROM downloads WHERE day = date('now')
   UNION ALL SELECT 'last 7 days', COUNT(*) FROM downloads WHERE day >= date('now','-6 days')"
echo; echo "Downloads per day (last 14 days)"
q "SELECT day, COUNT(*) FROM downloads WHERE day >= date('now','-13 days') GROUP BY day ORDER BY day"
echo
echo "People (opened the app)"
q "SELECT 'installs ever' AS k, COUNT(DISTINCT id) FROM pings
   UNION ALL SELECT 'active today', COUNT(DISTINCT id) FROM pings WHERE day = date('now')
   UNION ALL SELECT 'active last 7 days', COUNT(DISTINCT id) FROM pings WHERE day >= date('now','-6 days')
   UNION ALL SELECT 'active last 30 days', COUNT(DISTINCT id) FROM pings WHERE day >= date('now','-29 days')"
echo; echo "New installs per day (last 14 days)"
q "SELECT first, COUNT(*) FROM (SELECT id, MIN(day) AS first FROM pings GROUP BY id)
   WHERE first >= date('now','-13 days') GROUP BY first ORDER BY first"
echo; echo "Versions (last 7 days)"
q "SELECT version, COUNT(DISTINCT id) FROM pings WHERE day >= date('now','-6 days') GROUP BY version ORDER BY 2 DESC"
echo; echo "Countries (last 30 days)"
q "SELECT country, COUNT(DISTINCT id) FROM pings WHERE day >= date('now','-29 days') GROUP BY country ORDER BY 2 DESC"
