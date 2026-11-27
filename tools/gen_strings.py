#!/usr/bin/env python3
"""Builds Niramaya/Resources/Localizable.xcstrings from i18n/<lang>.json. English is the source.
A language file may be partial: missing keys fall back to English at runtime. Run after editing any i18n file."""
import glob
import json
import os

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
files = {os.path.splitext(os.path.basename(p))[0]: json.load(open(p, encoding="utf-8")) for p in sorted(glob.glob(os.path.join(root, "i18n", "*.json"))) if os.path.basename(p).count(".") == 1}
# Keys whose Hindi was machine drafted and has not been checked by a native speaker (i18n/hi.unreviewed.json).
unreviewed = set(json.load(open(os.path.join(root, "i18n", "hi.unreviewed.json"), encoding="utf-8"))) if os.path.exists(os.path.join(root, "i18n", "hi.unreviewed.json")) else set()
en = files["en"]
strings = {}
for key, text in en.items():
    locs = {"en": {"stringUnit": {"state": "translated", "value": text}}}
    for lang, d in files.items():
        if lang == "en":
            continue
        if key in d:
            state = "needs_review" if (lang == "hi" and key in unreviewed) else "translated"
            locs[lang] = {"stringUnit": {"state": state, "value": d[key]}}
        else:
            # SwiftUI Text does not fall back to English when a language bundle lacks the key: it shows the raw key.
            # So a missing translation is written as the English text, flagged as needing a translation.
            locs[lang] = {"stringUnit": {"state": "needs_review", "value": text}}
    entry = {"extractionState": "manual", "localizations": locs}
    if key in unreviewed:
        entry["comment"] = "Hindi is machine drafted and unreviewed."
    strings[key] = entry
out = {"sourceLanguage": "en", "strings": strings, "version": "1.0"}
path = os.path.join(root, "Niramaya", "Resources", "Localizable.xcstrings")
with open(path, "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, indent=2)
print("wrote %d keys, languages: %s" % (len(strings), ", ".join(sorted(files))))
for lang, d in files.items():
    if lang != "en":
        print("  %s: %d of %d keys, missing %d" % (lang, len([k for k in d if k in en]), len(en), len([k for k in en if k not in d])))
