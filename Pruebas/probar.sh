#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-or-later
# Prueba RutaMoto contra un tablero simulado de 675 SR-R, sin moto y sin Xcode (unos 60 s ya compilado).
# Deja capturas, vídeo y registros en Pruebas/salida/.
set -uo pipefail
cd "$(dirname "$0")"
SALIDA="${SALIDA:-$PWD/salida}"; COMPILADO="${COMPILADO:-$PWD/.build}"; SEGUNDOS="${SEGUNDOS:-16}"
mkdir -p "$SALIDA"
# Con solo Command Line Tools, el SDK de macOS 27 no trae las macros de SwiftUI: se usa el 26.
if [[ "$(xcode-select -p)" == */CommandLineTools ]]; then
  SDK26=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.*.sdk 2>/dev/null | tail -1)
  [[ -n "$SDK26" ]] && export SDKROOT="$SDK26"
fi
swift build --scratch-path "$COMPILADO" > "$SALIDA/compilacion.txt" 2>&1 || { grep error: "$SALIDA/compilacion.txt"; exit 1; }

python3 ../Herramientas/fakedash/fakedash.py --scenario reconnect --dash cfdl16 --bind 127.0.0.1 --seconds "$SEGUNDOS" \
  --max-runtime 90 --probe-wait 60 --decode --strict --out-h264 "$SALIDA/tablero.h264" \
  --summary-json "$SALIDA/tablero.json" > "$SALIDA/tablero.txt" 2>&1 &
TABLERO=$!
"$COMPILADO/debug/PruebaMac" "$SALIDA" "$SEGUNDOS" -AppleLanguages "(es)" > "$SALIDA/app.txt" 2>&1
APP=$?
wait $TABLERO; DASH=$?
grep -E '^(OK|FALLO|APP|     )' "$SALIDA/app.txt"
if command -v ffmpeg > /dev/null; then
  ffmpeg -y -loglevel error -i "$SALIDA/tablero.h264" -vf "select=not(mod(n\,60))" -fps_mode vfr "$SALIDA/tablero-%02d.png"
fi
echo "app=$APP tablero=$DASH (0 = bien)"
[[ $APP -eq 0 && $DASH -eq 0 ]]
