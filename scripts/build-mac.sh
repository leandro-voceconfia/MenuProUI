#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="${DIST_DIR:-$PROJECT_DIR/dist}"
ARCH="${1:-all}"

case "$ARCH" in
  x64|arm64|all) ;;
  *)
    echo "Uso: $0 [x64|arm64|all]"
    exit 2
    ;;
esac

VERSION="$(sed -n 's:.*<Version>\([^<]*\)</Version>.*:\1:p' "$PROJECT_DIR/MenuProUI.csproj" | head -1)"
if [[ -z "$VERSION" ]]; then
  echo "Não foi possível ler a versão em MenuProUI.csproj."
  exit 1
fi

mkdir -p "$DIST_DIR"

create_macos_icon() {
  local app_dir="$1"
  local icon_source="$PROJECT_DIR/Assets/icon-512.png"
  local icon_target="$app_dir/Contents/Resources/MenuProUI.icns"

  if [[ ! -f "$icon_source" ]]; then
    echo "[macOS] Ícone não encontrado: $icon_source"
    exit 1
  fi

  if ! command -v python3 >/dev/null 2>&1; then
    echo "[macOS] python3 é necessário para gerar MenuProUI.icns."
    exit 1
  fi

  python3 - "$icon_source" "$icon_target" <<'PY'
from pathlib import Path
import struct
import sys

source = Path(sys.argv[1])
target = Path(sys.argv[2])
png = source.read_bytes()

if not png.startswith(b"\x89PNG\r\n\x1a\n"):
    raise SystemExit(f"{source} não é um arquivo PNG válido.")

if len(png) < 24 or struct.unpack(">II", png[16:24]) != (512, 512):
    raise SystemExit(f"{source} deve ter 512x512 pixels.")

chunk = b"ic09" + struct.pack(">I", len(png) + 8) + png
target.write_bytes(b"icns" + struct.pack(">I", len(chunk) + 8) + chunk)
PY
}

create_app_bundle() {
  local rid="$1"
  local arch="$2"
  local publish_dir="$PROJECT_DIR/publish/macos-$arch"
  local app_dir="$DIST_DIR/MenuProUI-$arch.app"

  echo "[macOS $arch] Publicando $rid..."
  rm -rf "$publish_dir" "$app_dir"
  dotnet publish "$PROJECT_DIR/MenuProUI.csproj" \
    -c Release \
    -r "$rid" \
    --self-contained true \
    -p:PublishSingleFile=false \
    -p:PublishTrimmed=false \
    -o "$publish_dir"

  mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
  cp -R "$publish_dir"/. "$app_dir/Contents/MacOS/"
  chmod +x "$app_dir/Contents/MacOS/MenuProUI"
  create_macos_icon "$app_dir"

  cat > "$app_dir/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>MenuProUI</string>
  <key>CFBundleIdentifier</key>
  <string>com.leandrovoceconfia.menuproui</string>
  <key>CFBundleName</key>
  <string>MenuProUI</string>
  <key>CFBundleDisplayName</key>
  <string>MenuProUI</string>
  <key>CFBundleIconFile</key>
  <string>MenuProUI.icns</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>$VERSION</string>
  <key>CFBundleVersion</key>
  <string>$VERSION</string>
  <key>LSMinimumSystemVersion</key>
  <string>12.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
EOF

  if command -v codesign >/dev/null 2>&1; then
    echo "[macOS $arch] Assinando bundle ad-hoc..."
    codesign --deep --force --sign - "$app_dir"
    codesign --verify --deep --strict "$app_dir"
  fi

  if command -v xattr >/dev/null 2>&1; then
    xattr -cr "$app_dir"
  fi
}

create_installer() {
  local arch="$1"
  local app_dir="$DIST_DIR/MenuProUI-$arch.app"
  local dmg="$DIST_DIR/menupro-ui_${VERSION}_macos_${arch}.dmg"
  local zip="$DIST_DIR/menupro-ui_${VERSION}_macos_${arch}.zip"
  local pkg="$DIST_DIR/menupro-ui_${VERSION}_macos_${arch}.pkg"
  local scripts="$DIST_DIR/.pkg-scripts-$arch"

  if command -v hdiutil >/dev/null 2>&1; then
    local staging="$DIST_DIR/.dmg-staging-$arch"
    rm -rf "$staging"
    mkdir -p "$staging"
    cp -R "$app_dir" "$staging/"
    ln -s /Applications "$staging/Applications"
    rm -f "$dmg"
    hdiutil create \
      -volname "MenuProUI $VERSION" \
      -srcfolder "$staging" \
      -ov \
      -format UDZO \
      "$dmg"
    rm -rf "$staging"
  else
    echo "[macOS $arch] hdiutil indisponível; criando ZIP portátil..."
    rm -f "$zip"
    (
      cd "$DIST_DIR"
      zip -qry "$(basename "$zip")" "$(basename "$app_dir")"
    )
  fi

  if command -v pkgbuild >/dev/null 2>&1; then
    echo "[macOS $arch] Criando instalador PKG..."
    rm -rf "$scripts"
    mkdir -p "$scripts"
    cat > "$scripts/postinstall" <<'POSTINSTALL'
#!/bin/bash
set -e
APP="/Applications/MenuProUI.app"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
chmod -R u+w "$APP" 2>/dev/null || true
exit 0
POSTINSTALL
    chmod +x "$scripts/postinstall"
    rm -f "$pkg"
    pkgbuild \
      --root "$app_dir" \
      --install-location "/Applications/MenuProUI.app" \
      --identifier "com.leandrovoceconfia.menuproui" \
      --version "$VERSION" \
      --scripts "$scripts" \
      "$pkg"
    rm -rf "$scripts"
  fi
}

build_arch() {
  local arch="$1"
  local rid="osx-$arch"
  create_app_bundle "$rid" "$arch"
  create_installer "$arch"
}

if [[ "$ARCH" == "all" ]]; then
  build_arch x64
  build_arch arm64
else
  build_arch "$ARCH"
fi

echo "Artefatos macOS gerados em $DIST_DIR"
