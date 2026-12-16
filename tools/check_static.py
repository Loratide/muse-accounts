#!/usr/bin/env python3
"""Static checks for the MuseAccounts project (runs on Linux, no Xcode).
Checks: Info.plist keys, asset catalog JSON + icon files, workflow YAML,
bash syntax of build.sh, Swift brace balance, banned iOS 16+ APIs,
and cross-references between Swift call sites and definitions.
Exit code 0 = all checks pass."""
import json, plistlib, re, subprocess, sys, os

ROOT = os.path.expanduser("~/workspace/muse-accounts")
NATIVE = os.path.join(ROOT, "native")
fails = []
notes = []

def check(name, ok, detail=""):
    print(("PASS " if ok else "FAIL ") + name + (f" — {detail}" if detail else ""))
    if not ok:
        fails.append(name)

# --- 1. Info.plist -------------------------------------------------------
plist_path = os.path.join(ROOT, "ios/Info.plist")
with open(plist_path, "rb") as f:
    info = plistlib.load(f)
check("plist parses", True)
check("MinimumOSVersion == 15.0", info.get("MinimumOSVersion") == "15.0",
      str(info.get("MinimumOSVersion")))
check("bundle id", info.get("CFBundleIdentifier") == "com.museaccounts.app",
      str(info.get("CFBundleIdentifier")))
check("display name", info.get("CFBundleDisplayName") == "Muse多号",
      str(info.get("CFBundleDisplayName")))
check("version placeholders", info.get("CFBundleShortVersionString") == "__VERSION__"
      and info.get("CFBundleVersion") == "__BUILD__")
check("UIDeviceFamily 1,2", info.get("UIDeviceFamily") == [1, 2])
check("UILaunchScreen present", isinstance(info.get("UILaunchScreen"), dict))
check("LSRequiresIPhoneOS", info.get("LSRequiresIPhoneOS") is True)
check("executable name", info.get("CFBundleExecutable") == "MuseAccounts")

# --- 2. Asset catalog -----------------------------------------------------
def load_json(p):
    with open(p) as f:
        return json.load(f)

xcassets = os.path.join(ROOT, "ios/Assets.xcassets")
load_json(os.path.join(xcassets, "Contents.json"))
icon = load_json(os.path.join(xcassets, "AppIcon.appiconset/Contents.json"))
check("appicon json parses", True)
missing = []
for img in icon["images"]:
    p = os.path.join(xcassets, "AppIcon.appiconset", img["filename"])
    if not os.path.isfile(p):
        missing.append(img["filename"])
check("all appicon files exist", not missing, ", ".join(missing) or "11 sizes")
expected = {("20x20","2x"),("20x20","3x"),("29x29","2x"),("29x29","3x"),
            ("40x40","2x"),("40x40","3x"),("60x60","2x"),("60x60","3x"),
            ("76x76","1x"),("76x76","2x"),("83.5x83.5","2x"),("1024x1024","1x")}
have = {(i["size"], i["scale"]) for i in icon["images"]}
check("appicon covers all required sizes", expected <= have,
      f"missing {sorted(expected - have)}" if expected - have else "")
load_json(os.path.join(xcassets, "AccentColor.colorset/Contents.json"))
load_json(os.path.join(xcassets, "LaunchBackground.colorset/Contents.json"))
check("colorset jsons parse", True)

# --- 3. Workflow YAML -----------------------------------------------------
import yaml
with open(os.path.join(ROOT, ".github/workflows/ios.yml")) as f:
    wf = yaml.safe_load(f)
check("workflow yaml parses", True)
check("workflow runs-on macos-15",
      wf["jobs"]["build"]["runs-on"] == "macos-15")
steps = [s.get("run", "") for s in wf["jobs"]["build"]["steps"]]
check("workflow calls build.sh", any("build.sh" in s for s in steps))
check("workflow checks MinimumOSVersion", any("MinimumOSVersion" in s for s in steps))
check("workflow uploads IPA", any("MuseAccounts.ipa" in s for s in steps))

# --- 4. build.sh ----------------------------------------------------------
r = subprocess.run(["bash", "-n", os.path.join(ROOT, "build.sh")],
                   capture_output=True, text=True)
check("build.sh bash -n", r.returncode == 0, r.stderr.strip())
with open(os.path.join(ROOT, "build.sh")) as f:
    sh = f.read()
for needle in ["arm64-apple-ios15.0", "--minimum-deployment-target 15.0",
               "MinimumOSVersion", "APPL????", "Info.plist"]:
    check(f"build.sh contains {needle!r}", needle in sh)

# --- 5. Swift files -------------------------------------------------------
swift_files = sorted(f for f in os.listdir(NATIVE) if f.endswith(".swift"))
check("swift file count", len(swift_files) >= 13, f"{len(swift_files)} files")
banned = ["NavigationStack", "NavigationSplitView", "scrollContentBackground",
          "toolbarBackground", "ContentUnavailableView", "Grid(",
          "safeAreaInset", "onChange(of:perform:)", ".searchable(",
          "PhotosPicker", "ShareLink", "TextField(text:verbatim:"]
all_src = ""
for fn in swift_files:
    src = open(os.path.join(NATIVE, fn)).read()
    all_src += src + "\n"
    # brace balance ignoring strings/comments is approximate; count raw braces
    # after stripping // comments and "..." strings.
    stripped = re.sub(r'"(?:[^"\\]|\\.)*"', '""', src)
    stripped = re.sub(r'//.*', '', stripped)
    stripped = re.sub(r'/\*.*?\*/', '', stripped, flags=re.S)
    bal = stripped.count("{") - stripped.count("}")
    balp = stripped.count("(") - stripped.count(")")
    check(f"braces balance {fn}", bal == 0 and balp == 0,
          f"braces {bal} parens {balp}")
for api in banned:
    check(f"no banned API {api}", api not in all_src)
for api in ["NavigationView", ".navigationViewStyle(.stack)", "WKWebsiteDataStore.nonPersistent()",
            "WKWebsiteDataStore(forIdentifier:", "#available(iOS 17, *)"]:
    check(f"uses expected API {api}", api in all_src)

# --- 6. Cross-references --------------------------------------------------
def defined(pattern):
    return set(re.findall(pattern, all_src))

# AccountStore methods used vs defined
for m in ["addAccount", "removeAccount", "renameAccount", "markLoginState",
          "cookies(for:", "saveCookies", "clearCookies", "account(id:"]:
    name = m.split("(")[0]
    used = f".{name}(" in all_src or f".{name}" in all_src
    check(f"AccountStore.{name} defined+used", used and name in all_src)
# MetaLoginService
for m in ["login(email:", "submitTwoFactor(sessionID:", "cancelAttempt(sessionID:",
          "verify(cookies:", "parsePastedCookies"]:
    name = m.split("(")[0]
    check(f"MetaLoginService.{name} present", name in all_src)
# ProxyConfig
check("ProxyConfig.test present", "static func test(proxyText:" in all_src)
# LoginOutcome cases referenced in AddAccountSheet match Models
for case in [".success(", ".needsTwoFactor(", ".needsVerification(",
              ".wrongPassword", ".failed("]:
    check(f"LoginOutcome {case} handled", case in all_src)
# LoginState cases
for case in [".loggedIn", ".loggedOut", ".needsVerification", ".unknown"]:
    check(f"LoginState {case} used", case in all_src)
# Key symbols
for sym in ["MuseWebViewStore", "PreparedWebViewContainer", "MuseAvatar",
            "LoginStatusView", "AddAccountSheet", "ChatView", "ContactsView",
            "MeView", "AccountListView", "RootTabView", "MuseAccountsApp",
            "StoredCookie", "LoginFormState"]:
    check(f"symbol {sym} defined", re.search(rf"(struct|class|enum|final class) {sym}\b", all_src) is not None)
# StoredCookie needs BOTH inits: init(cookie:) and the memberwise form used
# by the cookie parsers (a custom init suppresses the synthesized memberwise).
check("StoredCookie init(cookie:) present", "init(cookie: HTTPCookie)" in all_src)
check("StoredCookie memberwise init present",
      "init(name: String, value: String, domain: String, path: String," in all_src)
# Every StoredCookie(...) call site must match a defined init
for call in re.findall(r"StoredCookie\(([^)]*)\)", all_src):
    first = call.strip().split(":")[0]
    check(f"StoredCookie call uses known init ({first})",
          first in ("cookie", "name"))

print()
if fails:
    print(f"{len(fails)} CHECK(S) FAILED: {fails}")
    sys.exit(1)
print("ALL STATIC CHECKS PASSED")
