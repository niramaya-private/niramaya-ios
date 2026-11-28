#!/usr/bin/env python3
"""Builds Niramaya/Resources/Localizable.xcstrings from i18n/<lang>.json. English is the source.
A language file may be partial: missing keys carry the English text (state needs_review), because a language table that lacks a key shows the key itself. Run after editing any i18n file."""
import glob
import json
import os

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
files = {os.path.splitext(os.path.basename(p))[0]: json.load(open(p, encoding="utf-8")) for p in sorted(glob.glob(os.path.join(root, "i18n", "*.json"))) if os.path.basename(p).count(".") == 1}
# Keys whose Hindi was machine drafted and has not been checked by a native speaker (i18n/hi.unreviewed.json).
unreviewed = set(json.load(open(os.path.join(root, "i18n", "hi.unreviewed.json"), encoding="utf-8"))) if os.path.exists(os.path.join(root, "i18n", "hi.unreviewed.json")) else set()
en = files["en"]
strings = {}
def unit(text, state="translated"):
    """A plain string, or {"one": ..., "other": ...} for a count with plural forms (one catalogue plural variation per form)."""
    if isinstance(text, dict):
        return {"variations": {"plural": {cat: {"stringUnit": {"state": state, "value": v}} for cat, v in text.items()}}}
    return {"stringUnit": {"state": state, "value": text}}

for key, text in en.items():
    locs = {"en": unit(text)}
    for lang, d in files.items():
        if lang == "en":
            continue
        if key in d:
            state = "needs_review" if (lang == "hi" and key in unreviewed) else "translated"
            locs[lang] = unit(d[key], state)
        else:
            # Not translated yet: carry the English text so the app never shows a raw key in that language.
            locs[lang] = unit(text, "needs_review")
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
