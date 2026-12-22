#!/bin/zsh
# Double-click to build a release of Ebb. It makes Ebb.dmg, opens the app so you can
# try it, and opens GitHub's release form. Drop Ebb.dmg on the form, then publish.
cd "$(dirname "$0")" || exit 1

EBB_NO_OPEN=1 EBB_RELEASE=1 ./build.command || { echo; echo "Not released: the build failed."; exit 1; }
./scripts/package.sh || { echo; echo "Not released: the checks failed."; exit 1; }

version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
encode() { osascript -l JavaScript -e 'function run(a) { return encodeURIComponent(a[0]) }' "$1"; }
notes=$(encode "$(cat .github/release-notes.md)")

open -n dist/Ebb.app
open -R Ebb.dmg
open "https://github.com/Ezckye/ebb/releases/new?tag=v$version&target=main&title=Ebb%20$version&body=$notes"
echo
echo "READY: Ebb $version. Drag Ebb.dmg from Finder onto the release page, wait for it to upload, then click Publish release."
