"""Fail when a UI string is missing from the catalog, untranslated, unused, or hardcoded."""
import json
import pathlib
import re
import sys

catalog = json.loads(pathlib.Path("App/Resources/Localizable.xcstrings").read_text())["strings"]
prefixes = "|".join(sorted({key.split("_")[0] for key in catalog}))
used, families, errors = set(), set(), []
core = pathlib.Path("Packages/FlightCore/Sources/FlightCore")
for file in [*pathlib.Path("App").rglob("*.swift"), core / "AircraftFormat.swift"]:
    source = file.read_text().split('static let example')[0]
    source = re.sub(r'\bField\("[^"]*", ', 'Field(', source)  # JSON keys look like string keys
    families |= set(re.findall(r'"([a-z]+_(?:[a-z]+_)?)\\\(', source))  # "field_\(kind)"
    used |= set(re.findall(rf'"((?:{prefixes})_[A-Za-z0-9_]+)"', source))
    for text in re.findall(r'\b(?:Text|Label|Button|Toggle|Section|Picker)\("([^"]*)"', source):
        if text not in catalog:
            errors.append(f"{file}: not in the catalog: {text!r}")
errors += [f"missing from catalog: {key}" for key in sorted(used - set(catalog))]
errors += [f"unused: {key}" for key in sorted(catalog) if key not in used and not any(key.startswith(f) for f in families)]
# Every case of an enum that is used to build a key needs a string.
enums = {"field_": "DataFieldKind", "fieldinfo_": "DataFieldKind"}
source = (core / "DataField.swift").read_text().split("public var id")[0]
cases = [c.strip() for line in re.findall(r"case (.+)", source) for c in line.split(",")]
errors += [f"missing from catalog: {p}{c}" for p in enums for c in cases if p + c not in catalog]
for key, entry in catalog.items():
    texts = {}
    for language in ("de", "en"):
        texts[language] = entry["localizations"].get(language, {}).get("stringUnit", {}).get("value", "")
        if not texts[language]:
            errors.append(f"{key}: no {language} translation")
    if texts["de"].count("%") != texts["en"].count("%"):
        errors.append(f"{key}: different placeholders")
print("\n".join(errors) or f"{len(catalog)} strings complete in de and en")
sys.exit(bool(errors))
