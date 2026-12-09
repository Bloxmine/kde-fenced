#!/bin/sh
# Recompile the fence shaders (needs Qt 6's qsb, e.g. /usr/lib/qt6/bin/qsb).
set -e
cd "$(dirname "$0")/../contents/shaders"
QSB=$(command -v qsb || command -v qsb6 || echo /usr/lib/qt6/bin/qsb)
for f in *.frag; do
    "$QSB" --glsl "100 es,120,150" --hlsl 50 --msl 12 -o "$f.qsb" "$f"
    echo "built $f.qsb"
done
