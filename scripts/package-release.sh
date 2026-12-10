#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Vein"
VERSION="$(tr -d '[:space:]' < "${ROOT_DIR}/VERSION")"
APP_BUNDLE="${VEIN_APP_BUNDLE_OVERRIDE:-${ROOT_DIR}/${APP_NAME}.app}"
ICON_ICNS="${APP_BUNDLE}/Contents/Resources/AppIcon.icns"

DMG_FINAL="${ROOT_DIR}/${APP_NAME}-${VERSION}.dmg"
ZIP_FINAL="${ROOT_DIR}/${APP_NAME}-${VERSION}.zip"
ZIP_SHA256="${ZIP_FINAL}.sha256"
DMG_TMP_RW="${ROOT_DIR}/.build/${APP_NAME}-rw.dmg"
STAGING_DIR="${ROOT_DIR}/.build/dmg_staging"
ZIP_STAGE_ROOT="${ROOT_DIR}/.build/zip_staging"
ZIP_STAGE_FOLDER="${ZIP_STAGE_ROOT}/${APP_NAME}-${VERSION}"

# 1. Build latest release .app
"${ROOT_DIR}/scripts/build-app.sh"

if [[ ! -d "${APP_BUNDLE}" ]]; then
    echo "Error: ${APP_BUNDLE} not found" >&2
    exit 1
fi

echo "▸ Staging DMG & ZIP contents…"
rm -rf "${STAGING_DIR}" "${ZIP_STAGE_ROOT}" "${DMG_TMP_RW}" "${DMG_FINAL}" "${ZIP_FINAL}" "${ZIP_SHA256}"
mkdir -p "${STAGING_DIR}" "${ZIP_STAGE_FOLDER}"

cp -R "${APP_BUNDLE}" "${STAGING_DIR}/${APP_NAME}.app"
ln -s /Applications "${STAGING_DIR}/Applications"
if [[ -f "${ICON_ICNS}" ]]; then
    cp "${ICON_ICNS}" "${STAGING_DIR}/.VolumeIcon.icns"
fi

cp -R "${APP_BUNDLE}" "${ZIP_STAGE_FOLDER}/${APP_NAME}.app"
ln -s /Applications "${ZIP_STAGE_FOLDER}/Applications"

echo "▸ Creating ZIP archive & SHA-256 checksum…"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "${ZIP_STAGE_FOLDER}" "${ZIP_FINAL}"
(cd "${ROOT_DIR}" && /usr/bin/shasum -a 256 "$(basename "${ZIP_FINAL}")" > "${ZIP_SHA256}")

echo "▸ Creating DMG image…"
hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${STAGING_DIR}" \
    -ov \
    -format UDRW \
    -fs HFS+ \
    "${DMG_TMP_RW}" >/dev/null

MOUNT_POINT="/Volumes/${APP_NAME}"
if [[ -d "${MOUNT_POINT}" ]]; then
    hdiutil detach "${MOUNT_POINT}" -force >/dev/null 2>&1 || true
fi

ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "${DMG_TMP_RW}")"
DEVICE="$(echo "${ATTACH_OUT}" | awk '/^\/dev\// {print $1; exit}')"
MOUNT_DIR="$(echo "${ATTACH_OUT}" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"

if [[ -n "${MOUNT_DIR}" && -f "${MOUNT_DIR}/.VolumeIcon.icns" ]]; then
    if command -v SetFile >/dev/null 2>&1; then
        SetFile -a C "${MOUNT_DIR}" || true
        SetFile -a V "${MOUNT_DIR}/.VolumeIcon.icns" || true
    fi
fi

sync
if [[ -n "${DEVICE}" ]]; then
    hdiutil detach "${DEVICE}" -quiet || hdiutil detach "${DEVICE}" -force -quiet || true
fi

echo "▸ Compressing final read-only DMG (UDZO)…"
hdiutil convert "${DMG_TMP_RW}" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -o "${DMG_FINAL}" >/dev/null

rm -rf "${STAGING_DIR}" "${ZIP_STAGE_ROOT}" "${DMG_TMP_RW}"

echo "▸ Verifying DMG integrity…"
hdiutil verify "${DMG_FINAL}" >/dev/null

echo "✓ Release packages ready:"
ls -lh "${ZIP_FINAL}" "${ZIP_SHA256}" "${DMG_FINAL}"
echo "  SHA-256: $(cat "${ZIP_SHA256}")"
