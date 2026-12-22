#!/bin/zsh
# Double-click to build Ebb and open it. The log goes to logs/build.log.
cd "$(dirname "$0")" || exit 1
mkdir -p logs dist
log=logs/build.log
exec > >(tee "$log") 2>&1

echo "macOS $(sw_vers -productVersion), $(uname -m)"
echo "Tools: $(xcode-select -p 2>&1)"
if ! xcrun --find swift >/dev/null 2>&1; then
  echo "RESULT: NO TOOLS. Install Xcode 26 or later from the App Store, open it once, then run this again."
  exit 1
fi
xcrun swift --version 2>&1 | head -2
echo "SDK $(xcrun --sdk macosx --show-sdk-version 2>&1)"

if ! xcrun swift build -c release --product Ebb; then
  echo "RESULT: BUILD FAILED"
  exit 1
fi

app=dist/Ebb.app
pkill -x Ebb; sleep 0.5
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(xcrun swift build -c release --show-bin-path)/Ebb" "$app/Contents/MacOS/Ebb"
cp Resources/Info.plist "$app/Contents/Info.plist"
iconutil -c icns Resources/Ebb.iconset -o "$app/Contents/Resources/Ebb.icns"

# macOS ties the audio permission to the signature. With no certificate the app is
# signed ad hoc, and macOS may ask for permission again after each build.
# A release never uses a development certificate, which would put a personal name in the download.
kinds='Developer ID Application|Apple Development'
[[ -n $EBB_RELEASE ]] && { kinds='Developer ID Application'; strip -S "$app/Contents/MacOS/Ebb"; }
identity=$(security find-identity -v -p codesigning | awk -v kinds="$kinds" '$0 ~ kinds {print $2; exit}')
if codesign --force --options runtime --sign "${identity:--}" "$app"; then
  echo "Signed: $([[ -n $identity ]] && echo certificate || echo ad hoc)"
else
  echo "RESULT: SIGNING FAILED"
  exit 1
fi

[[ -n $EBB_NO_OPEN ]] || open -n "$app" --args --log "$PWD/logs/app.log"
echo "RESULT: OK"
