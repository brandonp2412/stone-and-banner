"""Generate Android Firebase resources and Dart defines from public app config."""
import json
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

root = Path(__file__).resolve().parent.parent
if len(sys.argv) != 3 or not sys.argv[2].startswith("https://"):
    raise SystemExit("Usage: configure_push_android.py google-services.json https://notification-worker")
data = json.loads(Path(sys.argv[1]).read_text())
client = next(c for c in data["client"] if c["client_info"]["android_client_info"]["package_name"] == "nz.stone_and_banner")
project = data["project_info"]
values = {
    "google_app_id": client["client_info"]["mobilesdk_app_id"],
    "google_api_key": client["api_key"][0]["current_key"],
    "gcm_defaultSenderId": project["project_number"],
    "project_id": project["project_id"],
}
resources = ET.Element("resources")
for name, value in values.items():
    ET.SubElement(resources, "string", {"name": name, "translatable": "false"}).text = value
destination = root / "android/app/src/main/res/values/firebase_push.xml"
ET.indent(resources)
ET.ElementTree(resources).write(destination, encoding="utf-8", xml_declaration=True)
defines = {
    "STONE_PUSH_URL": sys.argv[2],
    "STONE_FCM_PROJECT": values["project_id"],
    "STONE_FCM_ANDROID_APP_ID": values["google_app_id"],
    "STONE_FCM_API_KEY": values["google_api_key"],
    "STONE_FCM_SENDER_ID": values["gcm_defaultSenderId"],
}
(root / "push-defines.local.json").write_text(json.dumps(defines, indent=2)+"\n")
