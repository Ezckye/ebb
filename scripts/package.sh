#!/bin/zsh
# Checks that the built app launches, then packs it as Ebb.dmg. Used by release.command.
set -e
cd "$(dirname "$0")/.."
mkdir -p logs
dist/Ebb.app/Contents/MacOS/Ebb --log "$PWD/logs/app.log" &
pid=$!
sleep 6
kill -0 $pid || { echo "Ebb quit right after launch"; exit 1; }
kill $pid
cat logs/app.log
codesign --verify --strict --verbose=2 dist/Ebb.app
rm -rf dmg Ebb.dmg
mkdir dmg
ditto dist/Ebb.app dmg/Ebb.app
ln -s /Applications dmg/Applications
cp LICENSE dmg/License.txt
hdiutil create -volname Ebb -srcfolder dmg -ov -format UDZO Ebb.dmg
shasum -a 256 Ebb.dmg | tee Ebb.dmg.sha256
echo "PACKAGE: OK"
