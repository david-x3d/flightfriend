"""Fail when a UI string is missing from the catalog, untranslated, unused, or hardcoded."""
import json
import pathlib
import re
import sys

catalog = json.loads(pathlib.Path("App/Resources/Localizable.xcstrings").read_text())["strings"]
prefixes = "common|nav|unit|ab|map|svt|plan|fuel|wx|log|ac|set"
used, errors = set(), []
for file in pathlib.Path("App").rglob("*.swift"):
    source = file.read_text()
    used |= set(re.findall(rf'"((?:{prefixes})_[a-z0-9_]+)', source))
    for text in re.findall(r'\b(?:Text|Label|Button)\("([^"]*)"', source):
        if not re.match(rf"(?:{prefixes})_", text):
            errors.append(f"{file}: hardcoded text {text!r}")
keys = {key.split(" ")[0] for key in catalog}
errors += [f"missing from catalog: {key}" for key in sorted(used - keys)]
errors += [f"unused: {key}" for key in sorted(keys - used)]
for key, entry in catalog.items():
    for language in ("de", "en"):
        if not entry["localizations"].get(language, {}).get("stringUnit", {}).get("value"):
            errors.append(f"{key}: no {language} translation")
print("\n".join(errors) or f"{len(catalog)} strings complete in de and en")
sys.exit(bool(errors))
