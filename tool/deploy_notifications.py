"""Deploy only the notification Worker, never signalling."""
import json
import re
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parent.parent
config = root / "wrangler.notifications.local.jsonc"
signal = json.loads((root / "wrangler.signalling.jsonc").read_text())
if not config.is_file():
    raise SystemExit("Missing notification deployment configuration")
data = json.loads(re.sub(r"(?m)^\s*//.*$", "", config.read_text()))
account = data.get("account_id", "")
if not re.fullmatch(r"[a-f0-9]{32}", account):
    raise SystemExit("Invalid Cloudflare account ID")
if data.get("name") != "stone-banner-notifications" or data.get("main") != "tool/stone_banner_push_worker.js":
    raise SystemExit("Refusing to overwrite signalling")
subprocess.run(["npx", "--offline", "wrangler", "deploy", "--config", str(config)], cwd=root, check=True)
