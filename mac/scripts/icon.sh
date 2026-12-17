#!/bin/bash
# Draws App/Nursi.icns from App/CupGlyph.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
mkdir "${work}/Nursi.iconset"
swiftc App/CupGlyph.swift scripts/icon/main.swift -o "${work}/icon"
"${work}/icon" "${work}/Nursi.iconset"
iconutil -c icns "${work}/Nursi.iconset" -o App/Nursi.icns
