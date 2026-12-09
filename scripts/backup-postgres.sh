#!/usr/bin/env bash
set -euo pipefail
umask 077
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MK="$SCRIPT_DIR/mk.sh"
if [[ ! -x "$MK" ]]; then
  printf 'Missing executable wrapper: %s\nFrom the repository root, run: cp -n mk.example.sh scripts/mk.sh && chmod +x scripts/mk.sh\n' "$MK" >&2
  exit 1
fi
NS="${APP_NAMESPACE:-appointment-booking}"
BACKUP_DIR="${BACKUP_DIR:-$HOME/Downloads/appointment-booking-kubernetes/backups}"
mkdir -p "$BACKUP_DIR"
BACKUP_FILE="$BACKUP_DIR/appointment_booking_$(date +%Y%m%d_%H%M%S).dump"
TMP_FILE=$(mktemp "$BACKUP_DIR/.appointment_booking.XXXXXX")
trap 'rm -f "$TMP_FILE"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

"$MK" kubectl -- exec postgres-0 -n "$NS" -- \
  pg_dump -w -U appointment -d appointment_booking --format=custom > "$TMP_FILE"

test -s "$TMP_FILE"
"$MK" kubectl -- exec -i postgres-0 -n "$NS" -- \
  pg_restore --list < "$TMP_FILE" > /dev/null

# Do not overwrite an existing backup, even if two runs use the same timestamp.
ln "$TMP_FILE" "$BACKUP_FILE"
rm -f "$TMP_FILE"
chmod 600 "$BACKUP_FILE"
ls -lh "$BACKUP_FILE"
printf 'Backup created; archive catalog readable. Full restore not tested.\n'
