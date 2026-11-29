#!/bin/bash
# 一键构建 ArchivePilot.app
# 用法: ./build.sh [release|debug]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

CONFIG="${1:-release}"
echo "==> 编译 ($CONFIG)"
swift build -c "$CONFIG"

BIN="$(swift build -c "$CONFIG" --show-bin-path)/ArchivePilot"
APP="$ROOT/build/ArchivePilot.app"

echo "==> 组装 app bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ArchivePilot"

if [ ! -f build/AppIcon.icns ]; then
    echo "==> 生成图标"
    rm -rf build/icon.iconset
    swiftc -O Tools/make_icon.swift -o build/make_icon
    ./build/make_icon build/icon.iconset >/dev/null
    iconutil -c icns build/icon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>ArchivePilot</string>
    <key>CFBundleDisplayName</key><string>ArchivePilot</string>
    <key>CFBundleExecutable</key><string>ArchivePilot</string>
    <key>CFBundleIdentifier</key><string>site.zhuzhi.archivepilot</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>压缩包</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSHandlerRank</key><string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.zip-archive</string>
                <string>org.7-zip.7-zip-archive</string>
                <string>com.rarlab.rar-archive</string>
                <string>public.tar-archive</string>
                <string>org.gnu.gnu-zip-archive</string>
                <string>org.tukaani.xz-archive</string>
                <string>public.bzip2-archive</string>
            </array>
        </dict>
    </array>
    <key>UTImportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key><string>org.7-zip.7-zip-archive</string>
            <key>UTTypeDescription</key><string>7-Zip 压缩包</string>
            <key>UTTypeConformsTo</key><array><string>public.data</string><string>public.archive</string></array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key><array><string>7z</string></array>
                <key>public.mime-type</key><array><string>application/x-7z-compressed</string></array>
            </dict>
        </dict>
        <dict>
            <key>UTTypeIdentifier</key><string>com.rarlab.rar-archive</string>
            <key>UTTypeDescription</key><string>RAR 压缩包</string>
            <key>UTTypeConformsTo</key><array><string>public.data</string><string>public.archive</string></array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key><array><string>rar</string></array>
                <key>public.mime-type</key><array><string>application/x-rar-compressed</string></array>
            </dict>
        </dict>
        <dict>
            <key>UTTypeIdentifier</key><string>org.tukaani.xz-archive</string>
            <key>UTTypeDescription</key><string>XZ 压缩文件</string>
            <key>UTTypeConformsTo</key><array><string>public.data</string><string>public.archive</string></array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key><array><string>xz</string></array>
                <key>public.mime-type</key><array><string>application/x-xz</string></array>
            </dict>
        </dict>
        <dict>
            <key>UTTypeIdentifier</key><string>public.bzip2-archive</string>
            <key>UTTypeDescription</key><string>Bzip2 压缩文件</string>
            <key>UTTypeConformsTo</key><array><string>public.data</string><string>public.archive</string></array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key><array><string>bz2</string></array>
                <key>public.mime-type</key><array><string>application/x-bzip2</string></array>
            </dict>
        </dict>
    </array>
</dict>
</plist>
PLIST

echo "==> 临时签名"
codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "  (签名跳过，自用不影响)"

echo "==> 完成: $APP"
echo "    打开: open '$APP'"
