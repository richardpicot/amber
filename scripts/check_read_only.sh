#!/bin/sh
# Production-only guardrail. Simulator fixture helpers never ship in the app.
set -eu
cd "$(dirname "$0")/.."
if rg -n 'performChanges|PHAssetChangeRequest|PHAssetCollectionChangeRequest|PHCollectionListChangeRequest|UIImageWriteToSavedPhotosAlbum|UISaveVideoAtPathToSavedPhotosAlbum|UIActivityViewController|registerForDragAndDrop|UIDragInteraction|PHPickerViewController' Flipbook --glob '*.swift'; then
  echo 'Unexpected mutation, export, or transfer API in production sources.' >&2
  exit 1
fi
echo 'View-only audit passed: no photo mutation or sharing APIs in production sources.'
