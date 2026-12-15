#!/bin/bash
# Bygger och testar Butlern på en Mac hos Codemagic.
#   verktyg/bygg.sh snabbt   enhetstester, bilder på stranden + appen
#   verktyg/bygg.sh fullt    även UI-tester, bilder och filmer
# Grönt bygge: appen läggs på grenen "app" (därifrån hämtar verktyg/installera.ps1 den).
# Alltid: loggen läggs på grenen "bygglogg".
# GITHUB_TOKEN ligger krypterad hos Codemagic och får bara skriva i det här repot.
set -eo pipefail
SORT=${1:-snabbt}
NR=$((100 + ${PROJECT_BUILD_NUMBER:?}))
SHA=$(git rev-parse HEAD)
STATUS=failure
if [ -z "$GITHUB_TOKEN" ]; then echo "GITHUB_TOKEN saknas i gruppen github hos Codemagic"; exit 1; fi
FJARR="https://x-access-token:$GITHUB_TOKEN@github.com/${CM_REPO_SLUG:?}.git"
# Kolla nyckeln direkt, så att inga minuter går åt i onödan.
git ls-remote -q "$FJARR" HEAD > /dev/null 2>&1 || { echo "GITHUB_TOKEN kommer inte åt repot"; exit 1; }

ladda_upp() { # mapp gren meddelande
  ( cd "$1"; git init -q -b "$2"; git add -A -f
    git -c user.name=bygge -c user.email=bygge@localhost commit -qm "$3"
    git push -qf "$FJARR" "$2" 2> /dev/null ) || { echo "kunde inte ladda upp till $2"; return 1; }
}
logg() {
  set +e
  mkdir -p logg
  echo "$STATUS $NR $SHA" > logg/status.txt
  for f in test bygg; do
    [ -f $f.log ] || continue
    grep -E "error:|warning:|failed|passed|\*\* " $f.log | sort -u | head -80 > logg/$f.txt
    tail -60 $f.log >> logg/$f.txt
  done
  cp himmel-*.png skarm.png on.png film.mp4 rost.mp4 /tmp/felsok/*.png /tmp/felsok/*.txt logg/ 2> /dev/null
  [ "$SORT" = fullt ] && grep MATT test.log > logg/matt.txt
  ladda_upp logg bygglogg "Bygge $NR ($SORT)"
}
trap logg EXIT

command -v xcodegen > /dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install xcodegen
xcodegen generate
ID=$(xcrun simctl list devices available -j | jq -r '[.devices[][] | select(.name | startswith("iPhone"))] | ((map(select(.name == "iPhone 17 Pro")) | last) // last) | .udid')
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
xcrun simctl boot "$ID" || true
xcrun simctl bootstatus "$ID"
BARA="-only-testing:ButlernTests -only-testing:ButlernUITests/KeyboardTests/testBeachLook"
[ "$SORT" = fullt ] && BARA=
xcodebuild test -project Butlern.xcodeproj -scheme Butlern -destination "id=$ID" $BARA -derivedDataPath build CODE_SIGNING_ALLOWED=NO | tee test.log | tail -60

if [ "$SORT" = fullt ]; then
  spela_in() { xcrun simctl io "$ID" recordVideo --codec=hevc --force "$1" & FILM=$!; sleep 2; }
  klipp() { kill -INT $FILM; wait $FILM || true; }
  xcrun simctl install "$ID" build/Build/Products/Debug-iphonesimulator/Butlern.app
  spela_in film.mp4
  xcrun simctl launch "$ID" se.butlern.app -demo -klockan 18.8
  sleep 27
  klipp
  xcrun simctl io "$ID" screenshot skarm.png
  xcrun simctl terminate "$ID" se.butlern.app
  spela_in rost.mp4
  xcrun simctl launch "$ID" se.butlern.app -demo -rost -klockan 7.2
  sleep 24
  xcrun simctl launch "$ID" com.apple.Preferences
  sleep 8
  xcrun simctl io "$ID" screenshot on.png
  sleep 16
  klipp
  for KL in 5.2 7.4 12 17.6 20.2 23.5; do
    xcrun simctl terminate "$ID" se.butlern.app || true
    xcrun simctl launch "$ID" se.butlern.app -demo -lang -klockan $KL
    sleep 6
    xcrun simctl io "$ID" screenshot "himmel-$KL.png"
  done
fi

xcodebuild build -project Butlern.xcodeproj -scheme Butlern -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build CURRENT_PROJECT_VERSION=$NR CODE_SIGNING_ALLOWED=NO | tee bygg.log | tail -40
rm -rf Payload Butlern.ipa appen
mkdir Payload appen
cp -R build/Build/Products/Release-iphoneos/Butlern.app Payload/
# Appen och widgeten delar en mapp. Rättigheten följer med i en enkel signatur som Sideloadly sedan byter ut.
find Payload/Butlern.app \( -name "*.dylib" -o -name "*.framework" \) -prune -exec codesign --force --sign - {} \;
for DEL in Payload/Butlern.app/PlugIns/ButlernIsland.appex Payload/Butlern.app; do
  codesign --force --sign - --entitlements verktyg/rattigheter/delad-mapp.plist "$DEL"
done
codesign -d --entitlements - Payload/Butlern.app 2>&1 | grep -q group.se.butlern.app || { echo "rättigheten kom inte med"; exit 1; }
zip -qry Butlern.ipa Payload
cp Butlern.ipa appen/
ladda_upp appen app "v$NR $SHA"
STATUS=success
echo "KLART: v$NR"
