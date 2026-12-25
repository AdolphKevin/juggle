#!/bin/zsh
# 打包出 dist/Juggle.zip，用来发 GitHub Release。只打包，不上传
set -e
cd "${0:A:h}"
./build.sh
rm -f dist/Juggle.zip
ditto -ck --keepParent dist/Juggle.app dist/Juggle.zip
V=$(plutil -extract CFBundleShortVersionString raw dist/Juggle.app/Contents/Info.plist)
echo "已生成 $PWD/dist/Juggle.zip，$(lipo -archs dist/Juggle.app/Contents/MacOS/Juggle)，SHA-256 $(shasum -a 256 dist/Juggle.zip | cut -d' ' -f1)"
echo "发布：gh release create v$V dist/Juggle.zip --title \"Juggle $V\""
