#!/usr/bin/env bash
# Runs the Admin/Deputy web app on a fixed port (8080) so the browser origin
# is stable and can be allow-listed once in Supabase -> Authentication -> URL
# Configuration (Site URL / Redirect URLs: http://localhost:8080).
#
# Usage:  bash scripts/admin_run.sh
# Or:     ./scripts/admin_run.sh
set -uo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$APP_DIR" || exit 1

SUPABASE_URL="https://qbnwvshmbulwznxifmpe.supabase.co"
PUBLISHABLE_KEY="sb_publishable_77kaIpI7ern3_Nir1u8k1g_M7T6kmUo"
PORT="${1:-8080}"

echo "=============================================================="
echo " Trust Money Admin - launcher (web)"
echo "=============================================================="
echo "App dir   : $APP_DIR"
echo "Port      : $PORT"
echo "Origin    : http://localhost:$PORT"
echo "Supabase  : $SUPABASE_URL"
echo ""

echo "> Checking Supabase auth settings ..."
curl -s -m 15 "$SUPABASE_URL/auth/v1/settings" \
  -H "apikey: $PUBLISHABLE_KEY" \
  | python3 -c "
import json,sys
d=json.load(sys.stdin)
email=d.get('external',{}).get('email')
print(f'  - Email provider enabled: {email}')
if not email:
    print('  ! WARNING: Email provider is DISABLED in Supabase.')
    print('    Enable it: Authentication -> Providers -> Email -> Enable')
print('  - Sign up enabled:', not d.get('disable_signup'))
print('  - Auto-confirm emails:', d.get('mailer_autoconfirm'))
" 2>/dev/null || echo "  ! Could not read auth settings (network issue?)"

echo ""
echo "> IMPORTANT: in Supabase dashboard verify (Authentication -> URL Configuration):"
echo "    Site URL   : http://localhost:$PORT"
echo "    Redirect URLs: http://localhost:$PORT"
echo "  If the browser origin is not allow-listed, login fails with"
echo "  'ClientException: Failed to fetch' (CORS)."
echo ""

echo "> Launching Flutter web (admin entrypoint) ..."
exec flutter run -d chrome -t lib/admin/main.dart --web-port "$PORT"
