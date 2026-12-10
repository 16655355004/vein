#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Vein"
APP_VERSION="$(tr -d '[:space:]' < "${ROOT_DIR}/VERSION")"
APP_BUNDLE="${VEIN_APP_BUNDLE_OVERRIDE:-${ROOT_DIR}/${APP_NAME}.app}"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS}/MacOS"
RESOURCES_DIR="${CONTENTS}/Resources"

echo "▸ Building ${APP_NAME} v${APP_VERSION} (release, optimized)…"
cd "${ROOT_DIR}"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: release binary not found at ${BIN_PATH}" >&2
    exit 1
fi

echo "▸ Generating AppIcon.icns…"
ICONSET_DIR="${ROOT_DIR}/.build/Vein.iconset"
swift "${ROOT_DIR}/scripts/generate-icon.swift" "${ICONSET_DIR}"
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"
iconutil -c icns "${ICONSET_DIR}" -o "${RESOURCES_DIR}/AppIcon.icns"

echo "▸ Assembling ${APP_BUNDLE}…"
cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

cat > "${CONTENTS}/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>Vein</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.vein.git</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Vein</string>
    <key>CFBundleDisplayName</key>
    <string>Vein</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${APP_VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
EOF

# 优先使用稳定签名证书，确保自动更新后签名/Team ID 校验一致且权限不丢失
resolve_signing_identity() {
    if [[ -n "${VEIN_CODESIGN_IDENTITY:-}" ]]; then
        echo "${VEIN_CODESIGN_IDENTITY}"
        return
    fi

    local identities
    identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"

    local hash=""
    hash="$(echo "${identities}" | awk '/"Developer ID Application:/ {print $2; exit}')"
    if [[ -n "${hash}" ]]; then echo "${hash}"; return; fi

    hash="$(echo "${identities}" | awk '/"Apple Development:/ {print $2; exit}')"
    if [[ -n "${hash}" ]]; then echo "${hash}"; return; fi

    hash="$(echo "${identities}" | awk '/"Vein/ {print $2; exit}')"
    if [[ -n "${hash}" ]]; then echo "${hash}"; return; fi

    echo "-"
}

SIGN_IDENTITY="$(resolve_signing_identity)"
if [[ "${SIGN_IDENTITY}" == "-" ]]; then
    codesign --force --deep --sign - "${APP_BUNDLE}" >/dev/null 2>&1 || true
else
    echo "▸ Signing with certificate (${SIGN_IDENTITY})…"
    if ! codesign --force --deep --sign "${SIGN_IDENTITY}" "${APP_BUNDLE}"; then
        codesign --force --deep --sign - "${APP_BUNDLE}" >/dev/null 2>&1 || true
    fi
fi

touch "${APP_BUNDLE}"
SIZE="$(du -sh "${APP_BUNDLE}" | awk '{print $1}')"
echo "✓ Built ${APP_BUNDLE} (${SIZE})"
