#!/usr/bin/env python3
"""Builds Niramaya/Resources/Localizable.xcstrings from i18n/<lang>.json. English is the source.
A language file may be partial: missing keys fall back to English at runtime. Run after editing any i18n file."""
import glob
import json
import os

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
files = {os.path.splitext(os.path.basename(p))[0]: json.load(open(p, encoding="utf-8")) for p in sorted(glob.glob(os.path.join(root, "i18n", "*.json")))}
en = files["en"]
strings = {}
for key, text in en.items():
    locs = {"en": {"stringUnit": {"state": "translated", "value": text}}}
    for lang, d in files.items():
        if lang != "en" and key in d:
            locs[lang] = {"stringUnit": {"state": "translated", "value": d[key]}}
    strings[key] = {"extractionState": "manual", "localizations": locs}
out = {"sourceLanguage": "en", "strings": strings, "version": "1.0"}
path = os.path.join(root, "Niramaya", "Resources", "Localizable.xcstrings")
with open(path, "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, indent=2)
print("wrote %d keys, languages: %s" % (len(strings), ", ".join(sorted(files))))
for lang, d in files.items():
    if lang != "en":
        print("  %s: %d of %d keys, missing %d" % (lang, len([k for k in d if k in en]), len(en), len([k for k in en if k not in d])))
