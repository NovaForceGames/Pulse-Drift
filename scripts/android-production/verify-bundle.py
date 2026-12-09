"""Verify a production-shaped Pulse Drift bundle; no Play credentials or upload."""
from argparse import ArgumentParser
from hashlib import sha256
from pathlib import Path
import re
import subprocess
from xml.etree import ElementTree as ET
from zipfile import ZipFile

p=ArgumentParser()
p.add_argument("bundle",type=Path)
p.add_argument("--bundletool",type=Path,required=True)
p.add_argument("--version-code",type=int)
p.add_argument("--version-name")
p.add_argument("--admob",action="store_true",help="Verify the 1.1.2 consent/AdMob candidate")
p.add_argument("--premium",action="store_true",help="Verify Billing and AdMob are present")
p.add_argument("--admob-app-id",help="Expected production App ID; omitted means Google test ID")
p.add_argument("--upload-cert-sha256",help="Verified upload certificate fingerprint from this app's Play Console")
args=p.parse_args()
args.admob=args.admob or args.premium
args.version_code=args.version_code or (112 if args.admob else 111)
args.version_name=args.version_name or ("1.1.2" if args.admob else "1.1.1")

def bundletool(*words):
    return subprocess.check_output(["java","-jar",str(args.bundletool),*words],text=True)

bundletool("validate","--bundle="+str(args.bundle))
manifest=ET.fromstring(bundletool("dump","manifest","--bundle="+str(args.bundle),"--module=base"))
android="{http://schemas.android.com/apk/res/android}"
assert manifest.attrib["package"]=="games.novaforce.pulsedrift"
assert manifest.attrib[android+"versionName"]==args.version_name
assert manifest.attrib[android+"versionCode"]==str(args.version_code)
assert manifest.find("uses-sdk").get(android+"targetSdkVersion")=="36"
assert manifest.find("uses-sdk").get(android+"minSdkVersion")=="24"
app=manifest.find("application")
assert app.get(android+"debuggable") not in ("true","1","0xffffffff")
assert any(a.get(android+"name")=="games.novaforce.pulsedrift.ProductionActivity" for a in app.findall("activity"))
metadata={m.get(android+"name"): m.get(android+"value") for m in app.findall("meta-data")}
if args.admob:
    assert metadata.get("com.google.android.gms.ads.APPLICATION_ID")==(
        args.admob_app_id or "ca-app-pub-3940256099942544~3347511713")
    assert metadata.get("com.google.android.gms.ads.DELAY_APP_MEASUREMENT_INIT") in ("true","1","0xffffffff")
else:
    assert not any("ads" in m.lower() for m in metadata)
if args.premium:
    assert metadata.get("com.google.android.play.billingclient.version") == "9.2.1"
permissions=sorted(node.get(android+"name", "") for node in manifest if node.tag.startswith("uses-permission"))
expected_permissions = {
    "android.permission.ACCESS_ADSERVICES_AD_ID",
    "android.permission.ACCESS_ADSERVICES_ATTRIBUTION",
    "android.permission.ACCESS_ADSERVICES_TOPICS",
    "android.permission.ACCESS_NETWORK_STATE",
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.INTERNET",
    "android.permission.WAKE_LOCK",
    "com.google.android.gms.permission.AD_ID",
    "games.novaforce.pulsedrift.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",
} if args.admob else set()
if args.premium:
    expected_permissions.add("com.android.vending.BILLING")
assert permissions == sorted(expected_permissions), f"Unexpected production permissions: {permissions}"
with ZipFile(args.bundle) as z:
    bundled=set(z.namelist())
    roots=("index.html","privacy.html","menu-bg.mp4","carrier-strike/realistic.html",
           "carrier-strike/audio/music-action.mp3","carrier-strike/vendor/three/build/three.module.js")
    assert all("base/assets/"+f in bundled for f in roots)
    if args.admob:
        assert "base/assets/pulse-ads-state.js" in bundled
        assert b'pulse-ads-state.js' in z.read("base/assets/index.html")
        assert b'pulse-ads-state.js' in z.read("base/assets/carrier-strike/realistic.html")
    assert len([f for f in bundled if f.startswith("base/assets/carrier-strike/audio/") and f.endswith(".mp3")]) >= 60
    is_signed=any(re.fullmatch(r"META-INF/[^/]+\.(RSA|EC|DSA)",f,re.I) for f in bundled)
    assert is_signed == bool(args.upload_cert_sha256), "Unexpected signing state"
    expected=Path("android-production/app/build/pulse-game-assets")
    assert (expected/"index.html").is_file(), "Run the production Gradle build before bundle verification"
    all_assets={"base/assets/"+f.relative_to(expected).as_posix() for f in expected.rglob("*") if f.is_file()}
    assert {n for n in bundled if n.startswith("base/assets/") and not n.endswith("/")}==all_assets
    assert z.read("base/assets/privacy.html")==Path("privacy.html").read_bytes(), "Use the repo-root Android privacy page"
    for f in expected.rglob("*"):
        if f.is_file():
            n="base/assets/"+f.relative_to(expected).as_posix()
            assert n in bundled and sha256(z.read(n)).digest()==sha256(f.read_bytes()).digest(),n
if args.upload_cert_sha256:
    normalized=re.sub("[: ]","",args.upload_cert_sha256).lower()
    assert re.fullmatch("[0-9a-f]{64}",normalized), "Use a Play upload certificate SHA-256"
    subprocess.run(["jarsigner","-verify",str(args.bundle)],check=True)
    output=subprocess.check_output(["keytool","-J-Duser.language=en","-printcert","-jarfile",str(args.bundle)],text=True)
    fingerprints=[x.replace(":","").lower() for x in re.findall(r"SHA256:\s*([A-Fa-f0-9:]+)",output)]
    assert fingerprints==[normalized],"Signing certificate differs from Play upload certificate"
print(f"{manifest.attrib['package']} {args.version_name} ({args.version_code}); minSdk 24, targetSdk 36; permissions: {permissions}")
print(f"All {len(all_assets)} staged assets match the AAB; Android root privacy verified.")
print("Verified Play upload signature." if args.upload_cert_sha256 else "UNSIGNED candidate: DO NOT UPLOAD TO PLAY.")
print("SHA-256:",sha256(args.bundle.read_bytes()).hexdigest())
