"""Writes what Xcode's own tools would make: string tables, Info.plist and the icon."""
import json
import pathlib
import plistlib
import re
import shutil
import sys

OUT = pathlib.Path("build/linux")
RESOURCES = pathlib.Path("App/Resources")
SETTINGS = {"MARKETING_VERSION": None, "CURRENT_PROJECT_VERSION": None}


def value(text):
    text = text.strip()
    if text.startswith("["):
        return [x.strip() for x in text[1:-1].split(",")]
    return {"{}": {}, "true": True, "false": False}.get(text, text)


def quoted(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


shutil.rmtree(OUT, ignore_errors=True)
project = pathlib.Path("project.yml").read_text()
for name in SETTINGS:
    SETTINGS[name] = re.search(rf"^ +{name}: (.+)$", project, re.M)[1]
block = re.search(r"^      properties:\n((?:        .+\n)+)", project, re.M)[1]
info = {}
for line in block.splitlines():
    key, text = line.strip().split(":", 1)
    info[key] = value(re.sub(r"\$\((\w+)\)", lambda m: SETTINGS[m[1]], text))

for table in ("Localizable", "InfoPlist"):
    strings = json.loads((RESOURCES / f"{table}.xcstrings").read_text())["strings"]
    for language in ("en", "de"):
        folder = OUT / f"{language}.lproj"
        folder.mkdir(parents=True, exist_ok=True)
        lines = [f"{quoted(k)} = {quoted(v['localizations'][language]['stringUnit']['value'])};" for k, v in sorted(strings.items())]
        (folder / f"{table}.strings").write_text("\n".join(lines) + "\n", encoding="utf8")
sdk = sys.argv[1]
info |= {"DTPlatformName": "iphoneos", "DTPlatformVersion": sdk, "DTSDKName": f"iphoneos{sdk}"}
(OUT / "Info.plist").write_bytes(plistlib.dumps(info))
shutil.copy(RESOURCES / "Assets.xcassets/AppIcon.appiconset/icon.png", OUT / "AppIcon.png")
