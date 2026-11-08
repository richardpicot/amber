#!/bin/sh
# Production-only guardrail. Simulator fixture helpers never ship in the app.
set -eu
cd "$(dirname "$0")/.."

sources=Flipbook
pattern='performChanges|PHAssetChangeRequest|PHAssetCollectionChangeRequest|PHCollectionListChangeRequest|UIImageWriteToSavedPhotosAlbum|UISaveVideoAtPathToSavedPhotosAlbum|UIActivityViewController|registerForDragAndDrop|UIDragInteraction|PHPickerViewController'

# An audit that scans nothing must not pass.
if [ -z "$(find "$sources" -name '*.swift' -print 2>/dev/null | head -n 1)" ]; then
  echo "View-only audit could not run: no Swift sources found in $sources/." >&2
  exit 2
fi

# grep exits 0 when it finds a match, 1 when it finds none, and 2 on error.
# Only 1 is a pass; anything else must fail rather than be read as "no match".
status=0
grep -rnE --include='*.swift' "$pattern" "$sources" || status=$?

case $status in
  0)
    echo 'Unexpected mutation, export, or transfer API in production sources.' >&2
    exit 1
    ;;
  1)
    echo 'View-only audit passed: no photo mutation or sharing APIs in production sources.'
    ;;
  *)
    echo "View-only audit could not run: grep exited with status $status." >&2
    exit "$status"
    ;;
esac
