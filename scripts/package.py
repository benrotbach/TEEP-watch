# Is the package complete? usage: package.py <Teep.app> | package.py profiles
import glob, os, plistlib, subprocess, sys
APP = "com.teepapp.teep"
NEED = {APP: ["healthkit"], APP + ".watchkitapp": ["healthkit", "groups"], APP + ".watchkitapp.face": ["groups"], APP + ".lock": []}
bad = []
def ok(what, right):
    print("ok  " if right else "BAD ", what)
    if not right: bad.append(what)

if sys.argv[1] == "profiles":
    # A profile without a permission means that it is not ticked in the App ID on developer.apple.com
    found = {}
    for d in ("~/Library/Developer/Xcode/UserData/Provisioning Profiles", "~/Library/MobileDevice/Provisioning Profiles"):
        for f in glob.glob(os.path.expanduser(d) + "/*.mobileprovision"):
            e = plistlib.loads(subprocess.run(["security", "cms", "-D", "-i", f], capture_output=True, check=True).stdout)["Entitlements"]
            found.setdefault(e["application-identifier"].split(".", 1)[1], []).append(e)
    for app, need in NEED.items():
        ok("profile for " + app, app in found)
        for e in found.get(app, []):
            if "healthkit" in need: ok("  HealthKit is on", e.get("com.apple.developer.healthkit") is True)
            if "groups" in need: ok("  App Group is on", "group.com.teepapp.app" in e.get("com.apple.security.application-groups", []))
else:
    phone = sys.argv[1]
    watch = phone + "/Watch/TeepWatch.app"
    parts = [phone, watch, watch + "/PlugIns/TeepFace.appex", phone + "/PlugIns/TeepLock.appex"]
    info = []
    for p, name in zip(parts, NEED):
        ok("part " + name, os.path.exists(p + "/Info.plist"))
        if bad: break
        i = plistlib.load(open(p + "/Info.plist", "rb"))
        info.append(i)
        print("     version", i.get("CFBundleShortVersionString"), "build", i.get("CFBundleVersion"))
        ok("  name", i.get("CFBundleIdentifier") == name)
        ok("  privacy file", os.path.exists(p + "/PrivacyInfo.xcprivacy"))
    if len(info) == len(parts):
        ok("one version for all", len({(i["CFBundleShortVersionString"], i["CFBundleVersion"]) for i in info}) == 1 and "$" not in info[0]["CFBundleVersion"])
        number = os.environ.get("PROJECT_BUILD_NUMBER")
        if number: ok("its own build number", info[0]["CFBundleVersion"] == number)
        for p, i in zip(parts[:2], info):
            name = i.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {})
            name = name.get("CFBundleIconName") if isinstance(name, dict) else name
            seen = subprocess.run(["xcrun", "assetutil", "--info", p + "/Assets.car"], capture_output=True, text=True).stdout
            ok("icon of " + i["CFBundleIdentifier"], (name or i.get("CFBundleIconName")) == "AppIcon" and "AppIcon" in seen)
        ok("no question about encryption", info[0].get("ITSAppUsesNonExemptEncryption") is False)
sys.exit(1 if bad else 0)
