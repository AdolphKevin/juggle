#!/bin/zsh
# 构建并打包成 dist/Juggle.app
set -e
cd "${0:A:h}"
swift build -c release --product Juggle
swift build -c release --product juggle-cli
APP="dist/Juggle.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp .build/release/Juggle "$APP/Contents/MacOS/Juggle"
cp .build/release/juggle-cli "$APP/Contents/Helpers/juggle"
strip -S "$APP/Contents/MacOS/Juggle" "$APP/Contents/Helpers/juggle" 2>/dev/null # 调试符号里写着源码在这台电脑上的路径，不带出去
cp assets/Juggle.icns "$APP/Contents/Resources/Juggle.icns" # 16、32 像素取自 icon-small.svg，其余取自 icon.svg
codesign --force -s - "$APP/Contents/Helpers/juggle"
# 有译文的语言都要列上：系统替应用补的字（取消按钮、菜单、选文件窗口）才会跟着换，系统设置里也才选得到。和 Lang 里的一致
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.juggle</string>
<key>CFBundleName</key><string>Juggle</string>
<key>CFBundleDisplayName</key><string>Juggle</string>
<key>CFBundleExecutable</key><string>Juggle</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>zh-Hans</string><string>zh-Hant</string><string>en</string><string>ja</string><string>ko</string><string>es</string><string>fr</string><string>de</string><string>pt-BR</string></array>
<key>CFBundleIconFile</key><string>Juggle</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.6</string>
<key>CFBundleVersion</key><string>7</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force -s - "$APP"
echo "已生成 $PWD/$APP"
