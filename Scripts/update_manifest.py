"""Generate a small, version-pinned GitHub release descriptor alongside the ZIP."""
import hashlib
import json
from pathlib import Path
import re
import sys

package = Path(sys.argv[1])
tag = package.stem.removeprefix("QuickNote-")
if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag) or package.name != f"QuickNote-{tag}.zip":
    raise SystemExit("Expected QuickNote-vX.Y.Z.zip")
download = "https://github.com/wilsonma0721-bit/QuickNote-For-MAC/releases/download"
notes = Path(sys.argv[2]).read_text(encoding="utf-8") if len(sys.argv) > 2 else ""
release = {
    "tag_name": tag,
    "body": notes[:1200],
    "assets": [{
        "name": package.name,
        "size": package.stat().st_size,
        "browser_download_url": f"{download}/{tag}/{package.name}",
        "digest": "sha256:" + hashlib.sha256(package.read_bytes()).hexdigest(),
    }],
}
package.with_name("latest.json").write_text(json.dumps(release, ensure_ascii=False), encoding="utf-8")
