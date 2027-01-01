#!/bin/bash
# One part of the checks: prepare, compile, phone, pictures, measuring, tapping, pulse, results; package, icon, sign
set -eo pipefail
cd "$(dirname "$0")/.."
mkdir -p build out
[ -f build/env ] && . build/env
P=(-project TeepWatch.xcodeproj -derivedDataPath build/dd CODE_SIGN_IDENTITY=- -quiet)

pick() { # system, word in the name, preferred word
  python3 - "$@" <<'PY'
import json, sys
system, word, best = sys.argv[1:]
d = json.load(open("build/devices.json"))["devices"]
key = lambda r: [int(x) for x in r.rsplit(system + "-", 1)[1].split("-")]
found = [(key(r), best in x["name"], x["name"], x["udid"]) for r, l in d.items() if "." + system + "-" in r for x in l if word in x["name"]]
if not found: sys.exit("no simulator: " + word)
v, _, name, udid = max(found)
print(name, v, file=sys.stderr)
print(udid)
PY
}
# the iPhone that this watch is paired with. A watch takes its apps away when its iPhone does not have them
partner() {
  xcrun simctl list pairs -j | python3 -c 'import json, sys
for p in json.load(sys.stdin)["pairs"].values():
    if p["watch"]["udid"] == sys.argv[1]: print(p["phone"]["name"], file=sys.stderr); print(p["phone"]["udid"]); break' "$1"
}
# both of them on, with TEEP on the iPhone, as with a person
together() {
  xcodebuild build "${P[@]}" -scheme Teep -destination "id=$PHONE"
  boot "$PHONE"; boot "$WATCH"
  xcrun simctl install "$PHONE" build/dd/Build/Products/Debug-iphonesimulator/Teep.app
  sleep 15
  xcrun simctl list pairs | grep -B2 -A2 "$WATCH"
}
boot() { xcrun simctl boot "$1" 2>/dev/null || true; xcrun simctl bootstatus "$1" -b; }

run_test() { # name, test class
  rm -rf build/$1.xcresult
  local code=0
  boot "$WATCH"
  xcodebuild test "${P[@]}" -scheme TeepWatch -destination "id=$WATCH" -only-testing:TeepWatchUITests/$2 "${@:3}" -collect-test-diagnostics never -resultBundlePath build/$1.xcresult || code=$?
  mkdir -p out/seen-$1
  xcrun xcresulttool export attachments --path build/$1.xcresult --output-path out/seen-$1 || true
  xcrun xcresulttool get test-results tests --path build/$1.xcresult > build/$1.json || true
  python3 - build/$1.json <<'PY' || true
import json, sys
def walk(n):
    if n.get("nodeType") == "Test Case": print(n["name"], n.get("result"))
    if n.get("nodeType") == "Failure Message": print(n["name"][:6000])
    for c in n.get("children", []): walk(c)
for n in json.load(open(sys.argv[1]))["testNodes"]: walk(n)
PY
  # did the app fall, or did the watch take it away? A report may come a little late
  if [ $code != 0 ]; then
    sleep 15
    xcrun simctl get_app_container "$WATCH" com.teepapp.teep.watchkitapp > /dev/null 2>&1 && echo "THE APP IS STILL INSTALLED" || echo "THE WATCH REMOVED THE APP"
    xcrun simctl spawn "$WATCH" log show --last 6m --style compact --predicate 'eventMessage CONTAINS "com.teepapp.teep" AND (eventMessage CONTAINS[c] "uninstall" OR eventMessage CONTAINS[c] "terminat" OR eventMessage CONTAINS[c] "exited")' 2>/dev/null | cut -c1-330 | tail -25 || true
  fi
  find "$HOME/Library/Logs/DiagnosticReports" -name "Teep*" -newer build/env -exec cp {} out/seen-$1/ \; 2>/dev/null || true
  find out/seen-$1 -name "Teep*.ips" | while read -r f; do echo "THE APP FELL: $f"; done
  return $code
}

part() {
  case $1 in
  prepare)
    xcodebuild -version
    curl -fsSL -o build/xcodegen.zip https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip
    echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  build/xcodegen.zip" | shasum -a 256 -c
    unzip -qo build/xcodegen.zip -d build
    # every upload needs a number of its own
    [ -n "$PROJECT_BUILD_NUMBER" ] && sed -i '' "s/CURRENT_PROJECT_VERSION: \"1\"/CURRENT_PROJECT_VERSION: \"$PROJECT_BUILD_NUMBER\"/" project.yml
    build/xcodegen/bin/xcodegen generate
    xcrun simctl list devices available -j > build/devices.json
    WATCH=$(pick watchOS Ultra Ultra)
    PHONE=$(partner "$WATCH")
    if [ -z "$PHONE" ]; then PHONE=$(pick iOS iPhone "Pro Max"); xcrun simctl pair "$WATCH" "$PHONE"; fi
    printf 'WATCH=%s\nPHONE=%s\n' "$WATCH" "$PHONE" > build/env
    G="$HOME/Library/Developer/CoreSimulator/Devices/$WATCH/data/Library/Preferences"
    mkdir -p "$G"
    defaults write "$G/.GlobalPreferences.plist" AppleLanguages -array he
    defaults write "$G/.GlobalPreferences.plist" AppleLocale he_IL
    ;;
  # everything is compiled once, first, so that a mistake costs a minute and not ten
  compile)
    xcodebuild build "${P[@]}" -scheme Teep -destination "id=$PHONE" > build/compile.log 2>&1 && xcodebuild build-for-testing "${P[@]}" -scheme TeepWatch -destination "id=$WATCH" >> build/compile.log 2>&1 || {
      grep -A3 "error:" build/compile.log | cut -c1-300 | head -60; tail -5 build/compile.log | cut -c1-300; return 1; }
    ;;
  phone)
    xcodebuild build "${P[@]}" -scheme Teep -destination "id=$PHONE"
    A=build/dd/Build/Products/Debug-iphonesimulator/Teep.app
    test -d $A/Watch/TeepWatch.app
    boot "$PHONE"
    xcrun simctl install "$PHONE" $A
    xcrun simctl launch "$PHONE" com.teepapp.teep
    sleep 25
    xcrun simctl io "$PHONE" screenshot "$PWD/out"/phone.png
    # a simulator that has just started may need a long time to load the page
    local said="" f="$(xcrun simctl get_app_container "$PHONE" com.teepapp.teep data)/Documents/probe.txt"
    for i in $(seq 30); do [ -f "$f" ] && break; sleep 3; done
    said=$(cat "$f" || true)
    # the page may answer before it is drawn. An empty picture is a small file
    for i in $(seq 24); do
      xcrun simctl io "$PHONE" screenshot "$PWD/out"/phone-later.png 2>/dev/null
      [ "$(stat -f %z out/phone-later.png)" -gt 120000 ] && break; sleep 10
    done
    echo "THE PAGE ANSWERS: $said, the picture $(stat -f %z out/phone-later.png) after $i"
    xcrun simctl shutdown "$PHONE"
    [ "$said" = bad ] && [ "$(stat -f %z out/phone-later.png)" -gt 120000 ]
    ;;
  pictures)
    xcodebuild build "${P[@]}" -scheme TeepWatch -destination "id=$WATCH"
    boot "$WATCH"
    xcrun simctl install "$WATCH" build/dd/Build/Products/Debug-watchsimulator/TeepWatch.app
    mkdir -p out/shots
    for s in ${SHOTS:-start other otherplan set warm warmrest super1 super2 superrest superpick holdset hold add addlist pick equip swapped swaprest menu rest next ask done none choose runstart runwork runfast runslow runhigh runrest runeasy rundone face}; do
      SIMCTL_CHILD_TEEP_SCREEN=$s xcrun simctl launch --terminate-running-process "$WATCH" com.teepapp.teep.watchkitapp
      if [ "$s" = start ]; then sleep 15; else sleep 4; fi
      xcrun simctl io "$WATCH" screenshot "$PWD/out"/shots/$s.png
    done
    ;;
  measuring)
    local code=0
    run_test measuring MeasureTests || code=$?
    grep -rh "PULSE asked" out/seen-measuring | cut -c1-400 || true
    return $code
    ;;
  # three times on a clean watch, and once more when the permission is already there
  pulse)
    local bad=0 i
    for i in 1 2 3 4; do
      if [ $i != 4 ]; then
        xcrun simctl shutdown "$WATCH" 2>/dev/null || true
        xcrun simctl erase "$WATCH"
      fi
      if run_test pulse$i MeasureTests > out/pulse$i.log 2>&1; then echo "PULSE RUN $i passed"; else echo "PULSE RUN $i failed"; bad=1; fi
      grep -rh "PULSE asked" out/seen-pulse$i | cut -c1-400 || true
    done
    [ $bad = 0 ]
    ;;
  tapping) together; run_test tapping FlowTests ;;
  # the same taps in four pieces, for slow Macs side by side
  tap-a) together; run_test $1 FlowTests/testWholeWorkout ;;
  tap-b) together; run_test $1 FlowTests/testOneMoreSet -only-testing:TeepWatchUITests/FlowTests/testChooseExercise ;;
  tap-e) together; run_test $1 FlowTests/testWarmAndPair ;;
  tap-c) together; run_test $1 FlowTests/testHoldAndAdd -only-testing:TeepWatchUITests/FlowTests/testNewExercise ;;
  tap-f) together; run_test $1 FlowTests/testOtherEquipment ;;
  tap-d) together; run_test $1 FlowTests/testAnotherWorkout -only-testing:TeepWatchUITests/FlowTests/testWholeRun -only-testing:TeepWatchUITests/FlowTests/testEndingEarly ;;
  # only the choice of another workout: its pictures and its taps
  equip) SHOTS="start set pick equip swapped swaprest" part pictures ;;
  other) SHOTS="start other otherplan" part pictures; run_test other FlowTests/testAnotherWorkout ;;
  # the workout on the iPhone: its screens, and then a real talk between a watch and an iPhone
  live) part screens; part talk ;;
  screens)
    xcodebuild build "${P[@]}" -scheme Teep -destination "id=$PHONE"
    boot "$PHONE"
    xcrun simctl install "$PHONE" build/dd/Build/Products/Debug-iphonesimulator/Teep.app
    mkdir -p out/live
    for s in ${SCREENS:-set zones holding holdadd rest list equip ask over warm warmrest super super2 superrest superlist lost small lock strava stravaon}; do
      SIMCTL_CHILD_TEEP_LIVE=$s xcrun simctl launch --terminate-running-process "$PHONE" com.teepapp.teep
      sleep 5
      # a slow Mac: an empty screen is a small file, the home screen a very big one
      for i in $(seq 12); do
        xcrun simctl io "$PHONE" screenshot "$PWD/out"/live/$s.png 2>/dev/null
        z=$(stat -f %z out/live/$s.png); [ $z -gt 90000 ] && [ $z -lt 1000000 ] && break; sleep 4
      done
      sleep 2; xcrun simctl io "$PHONE" screenshot "$PWD/out"/live/$s.png 2>/dev/null
      echo "SHOT $s $z after $i"
    done
    ;;
  talk)
    together
    local A=build/dd/Build/Products/Debug-iphonesimulator/Teep.app
    local W=build/dd/Build/Products/Debug-watchsimulator/TeepWatch.app
    [ -d $W ] || W=$A/Watch/TeepWatch.app
    xcrun simctl install "$WATCH" $W
    mkdir -p out/live
    local said="" f="" round
    for round in 1 2 3; do
      # two simulators do not always find each other. Then both start again, and the question is the same one
      if [ $round != 1 ]; then
        xcrun simctl shutdown "$WATCH" 2>/dev/null || true; xcrun simctl shutdown "$PHONE" 2>/dev/null || true
        sleep 5; boot "$PHONE"; boot "$WATCH"
        xcrun simctl install "$PHONE" $A; xcrun simctl install "$WATCH" $W
        sleep 30
      fi
      f="$(xcrun simctl get_app_container "$PHONE" com.teepapp.teep data)/Documents/live.txt"; rm -f "$f"
      SIMCTL_CHILD_TEEP_LINK=1 SIMCTL_CHILD_TEEP_SCREEN=set xcrun simctl launch --terminate-running-process "$WATCH" com.teepapp.teep.watchkitapp
      sleep 20
      SIMCTL_CHILD_TEEP_LIVE=try xcrun simctl launch --terminate-running-process "$PHONE" com.teepapp.teep
      for i in $(seq 400); do [ -f "$f" ] && break; sleep 3; done
      said=$(cat "$f" || true)
      echo "ROUND $round: $said"
      # only when they never met. Anything that went wrong in the talk itself is a failure
      case "$said" in "no workout: "*"reachable false"*) ;; *) break ;; esac
    done
    xcrun simctl io "$PHONE" screenshot "$PWD/out"/live/talk-phone.png
    xcrun simctl io "$WATCH" screenshot "$PWD/out"/live/talk-watch.png
    echo "THE TALK: $said"
    # from set 2 of the first exercise: one more set with a heavier weight, then the third exercise
    [ "$said" = "seen 1.0.0, other equipment 50.0 1, after a set 2.0.1.s2 weight 62.5, after a choice 2.2.1.s2, added 1 3 of 5, holding true, held true" ]
    ;;
  # the plan of today reaches the watch: first the watch asks for it, then the iPhone sends another one
  plan)
    together
    local A=build/dd/Build/Products/Debug-iphonesimulator/Teep.app
    local W=build/dd/Build/Products/Debug-watchsimulator/TeepWatch.app
    [ -d $W ] || W=$A/Watch/TeepWatch.app
    xcrun simctl install "$WATCH" $W
    mkdir -p out/plan
    SIMCTL_CHILD_TEEP_PLAN=keep xcrun simctl launch --terminate-running-process "$PHONE" com.teepapp.teep
    sleep 10
    xcrun simctl launch --terminate-running-process "$WATCH" com.teepapp.teep.watchkitapp
    local w="$(xcrun simctl get_app_container "$WATCH" com.teepapp.teep.watchkitapp data)/Documents"
    local h="$(xcrun simctl get_app_container "$PHONE" com.teepapp.teep data)/Documents"
    local f="$w/plan.txt"
    # a slow Mac: two simulators that have just started may need minutes until they see each other
    for i in $(seq 400); do grep -q keep "$f" 2>/dev/null && break; sleep 3; done
    echo "ASKED after $i:"; cat "$w/link.txt" "$h/link.txt" || true; echo
    local one=$(cat "$f" || true)
    SIMCTL_CHILD_TEEP_PLAN=send xcrun simctl launch --terminate-running-process "$PHONE" com.teepapp.teep
    for i in $(seq 400); do grep -q send "$f" 2>/dev/null && break; sleep 3; done
    echo "SENT after $i:"; tail -5 "$w/link.txt" || true; cat "$h/link.txt" || true; echo
    local two=$(cat "$f" || true)
    xcrun simctl io "$WATCH" screenshot "$PWD/out"/plan/watch.png
    echo "THE PLAN: asked '$one', sent '$two'"
    [ "$one" = "keep 1 true" ] && [ "$two" = "send 1 true" ]
    ;;
  # only the question about effort on the iPhone, in the rest and at the end, with time to load. A white picture is a small file
  look)
    xcodebuild build "${P[@]}" -scheme Teep -destination "id=$PHONE"
    boot "$PHONE"
    xcrun simctl install "$PHONE" build/dd/Build/Products/Debug-iphonesimulator/Teep.app
    mkdir -p out/look
    for s in set ask rest ask overask; do
      n=$((n + 1))
      SIMCTL_CHILD_TEEP_LIVE=$s xcrun simctl launch --terminate-running-process "$PHONE" com.teepapp.teep
      for t in 5 10; do
        sleep $t
        xcrun simctl io "$PHONE" screenshot "$PWD/out"/look/$n-$s-$t.png 2>/dev/null
      done
    done
    ls -l out/look
    [ -z "$(find out/look -name '*-10.png' -size -90k)" ]
    ;;
  # the whole workout, five times: does it ever stop in the middle?
  again)
    local code=0
    together
    run_test again FlowTests/testWholeWorkout -test-iterations 5 || code=$?
    grep -rh "PRESSES that" out/seen-again || true
    return $code
    ;;
  # the package as it goes to Apple, only without a signature
  package)
    xcodebuild archive -project TeepWatch.xcodeproj -scheme Teep -destination generic/platform=iOS -archivePath build/plain.xcarchive -derivedDataPath build/ddr CODE_SIGNING_ALLOWED=NO -quiet > build/package.log 2>&1 || {
      grep -A3 "error:" build/package.log | cut -c1-300 | head -60; tail -5 build/package.log | cut -c1-300; return 1; }
    grep "warning:" build/package.log | sort -u | cut -c1-250 | head -20 || true
    python3 scripts/package.py build/plain.xcarchive/Products/Applications/Teep.app
    ;;
  # the icon on the home screen of the phone
  icon)
    xcodebuild build "${P[@]}" -scheme Teep -destination "id=$PHONE"
    boot "$PHONE"
    xcrun simctl install "$PHONE" build/dd/Build/Products/Debug-iphonesimulator/Teep.app
    xcrun simctl launch "$PHONE" com.teepapp.teep
    sleep 12
    xcrun simctl terminate "$PHONE" com.teepapp.teep
    sleep 4
    xcrun simctl io "$PHONE" screenshot "$PWD/out"/home.png
    ;;
  # certificate and profiles for the four parts, then the signed package. The keys come from Codemagic, never from here
  sign)
    [ -n "$CERTIFICATE_PRIVATE_KEY" ] || { echo "CERTIFICATE_PRIVATE_KEY is missing (group: signing)"; return 1; }
    keychain initialize
    # the locked screen of the iPhone is a part of its own. Only when it is not there yet
    app-store-connect bundle-ids list --bundle-id-identifier com.teepapp.teep.lock --strict-match-identifier | grep -q com.teepapp.teep.lock ||
      app-store-connect bundle-ids create com.teepapp.teep.lock --name "TEEP lock screen" --platform IOS
    app-store-connect fetch-signing-files com.teepapp.teep --type IOS_APP_STORE --create
    python3 scripts/package.py profiles
    keychain add-certificates
    xcode-project use-profiles --archive-method app-store --custom-export-options '{"testFlightInternalTestingOnly": true}'
    xcode-project build-ipa --project TeepWatch.xcodeproj --scheme Teep
    python3 scripts/package.py build/ios/xcarchive/*.xcarchive/Products/Applications/Teep.app
    ;;
  results)
    cat out/results.txt
    for p in prepare phone pictures measuring tapping live; do grep -q "^$p passed" out/results.txt || bad=1; done
    [ -z "$bad" ]
    ;;
  *) echo "unknown part: $1"; return 2 ;;
  esac
}

if [ "$1" = results ]; then part results; exit; fi
# a part of its own shell, so that set -e holds inside it
if [ -z "$INNER" ]; then
  code=0; INNER=1 bash "$0" "$1" 2>&1 | tee out/$1.log || code=$?
  [ $code = 0 ] && echo "$1 passed" >> out/results.txt || echo "$1 failed ($code)" >> out/results.txt
  exit $code
fi
part "$1"
