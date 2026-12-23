#!/bin/bash
# Loads a backup of backup.sh into a new database and then swaps the names.
# The old database stays as personale_before_<time>, so nothing is lost.
# Stop the backend first. `personale restore` does that.
set -euo pipefail

file="$(realpath "${1:?Usage: restore.sh <personale-....sql.gz>}")"
cd "$(dirname "$0")"
read -r -a postgres <<<"${PERSONALE_POSTGRES:-docker compose exec -T postgres}"
sql() { "${postgres[@]}" psql -qAt -v ON_ERROR_STOP=1 -U personale -d "$1" "${@:2}"; }

if [[ "$(gunzip -c "$file" 2>/dev/null | tail -n 12)" != *"database dump complete"* ]]; then
    echo "This backup is not complete. Nothing was changed." >&2
    exit 1
fi
old="personale_before_$(date +%Y%m%d_%H%M%S)"
sql postgres -c "CREATE DATABASE personale_restore"
if ! gunzip -c "$file" | sql personale_restore >/dev/null || ! sessions="$(sql personale_restore -c 'SELECT COUNT(*) FROM app_sessions')"; then
    sql postgres -c "DROP DATABASE personale_restore"
    echo "This backup did not load. Nothing was changed." >&2
    exit 1
fi
sql postgres -c "ALTER DATABASE personale RENAME TO $old" || { sql postgres -c "DROP DATABASE personale_restore"; exit 1; }
sql postgres -c "ALTER DATABASE personale_restore RENAME TO personale"
echo "Restored $sessions sessions. The earlier database is kept as $old."
settings="$(dirname "$file")/settings.json"
if [[ -f "$settings" ]]; then echo "The settings of the app are in $settings. Copy that file to ~/.config/personale/ on a new computer."; fi
