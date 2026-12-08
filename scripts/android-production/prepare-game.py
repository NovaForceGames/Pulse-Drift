"""Materialize immutable iOS game assets with the Android-only production overlay."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

repo=Path(__file__).resolve().parents[2]
source=repo/"android/production-game"
overlay=repo/"android-production/overlays"
dest=Path(sys.argv[1]).resolve()
assert dest == (repo/"android-production/app/build/pulse-game-assets").resolve()
dest.parent.mkdir(parents=True,exist_ok=True)
sha=lambda f: hashlib.sha256(f.read_bytes()).hexdigest()
rules=json.loads((overlay/"manifest.json").read_text())
with TemporaryDirectory(prefix="pulse-production-",dir=dest.parent) as tmp:
    stage=Path(tmp)/"game"
    shutil.copytree(source,stage)
    for relative,rule in rules.items():
        path=stage/relative
        assert sha(path)==rule["original"],relative+" source revision changed"
        subprocess.run(["patch","-p1","--fuzz=0","--batch","--silent","-i",str(overlay/rule["patch"])],
                       cwd=stage,check=True)
        assert sha(path)==rule["production"],relative+" overlay result changed"
    # The shared game tree and its hashed Android overlays stay intact. Only
    # add a presentation-state observer and the current Android privacy policy.
    shutil.copyfile(repo/"privacy.html",stage/"privacy.html")
    shutil.copyfile(overlay/"ads-state.js",stage/"pulse-ads-state.js")
    for relative, tag in (
        ("index.html", '<script src="./pulse-ads-state.js"></script>'),
        ("carrier-strike/realistic.html", '<script src="../pulse-ads-state.js"></script>'),
    ):
        page=stage/relative
        html=page.read_bytes()
        closing=html.lower().rfind(b"</body>")
        if closing < 0:
            closing=html.lower().rfind(b"</html>")
        assert closing >= 0, relative+" has no document terminator"
        page.write_bytes(html[:closing]+tag.encode()+b"\n"+html[closing:])
    if dest.exists():
        shutil.rmtree(dest)
    stage.rename(dest)
