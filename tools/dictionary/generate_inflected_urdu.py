#!/usr/bin/env python3
"""Fill the missing Urdu gloss of regular inflected forms.

The dictionary merges every ``assets/dictionary/*.json`` pack by lowercase
headword (later path wins). WordNet enrichment supplies English definitions for
~111k headwords, but only the curated packs and the Wiktionary translation
dump carry Urdu — so an inflected form such as ``abashed`` or ``absorbs`` had no
Urdu at all, even though its lemma (``abash``, ``absorb``) is fully translated.

This script writes ``assets/dictionary/zzzz_z_inflected_urdu.json``: for every
headword that has no Urdu today but is a regular inflection (plural, past,
progressive, possessive) of a headword that *does* have verified Urdu, it
copies the source entry and adds the lemma's Urdu meanings, tagged with
``urduDerivedFrom``.

Run from the repository root:

    python3 tools/dictionary/generate_inflected_urdu.py
"""

from __future__ import annotations

import glob
import json
import os
import re
import sys

URDU_SCRIPT = re.compile(r"[\u0600-\u06FF]")
LATIN = re.compile(r"[A-Za-z]")
OUT_PATH = "assets/dictionary/zzzz_z_inflected_urdu.json"


def urdu_glosses(entry: dict) -> list[str]:
    raw = entry.get("urduMeanings") or []
    out: list[str] = []
    for value in raw:
        text = str(value).strip()
        if text and URDU_SCRIPT.search(text) and not LATIN.search(text):
            out.append(text)
    return out


def lemma_candidates(word: str) -> list[str]:
    """Bases of a regular inflection, most likely first."""
    cands: list[str] = []
    if word.endswith("'s"):
        cands.append(word[:-2])
    if word.endswith("ies") and len(word) > 4:
        cands.append(word[:-3] + "y")
    if word.endswith("ves"):
        cands.extend([word[:-3] + "f", word[:-3] + "fe"])
    if word.endswith("ied"):
        cands.append(word[:-3] + "y")
    if word.endswith("ed"):
        cands.extend([word[:-2], word[:-1]])
        if len(word) > 4 and word[-3] == word[-4] and word[-4] not in "aeiou":
            cands.append(word[:-3])
    if word.endswith("ing"):
        cands.extend([word[:-3], word[:-3] + "e"])
        if len(word) > 5 and word[-4] == word[-5] and word[-5] not in "aeiou":
            cands.append(word[:-4])
    if word.endswith("es"):
        cands.extend([word[:-2], word[:-1]])
    if word.endswith("s") and not word.endswith("ss"):
        cands.append(word[:-1])
    ordered: list[str] = []
    for cand in cands:
        if cand and cand != word and cand not in ordered:
            ordered.append(cand)
    return ordered


def load_merged() -> dict[str, dict]:
    merged: dict[str, dict] = {}
    out_name = os.path.basename(OUT_PATH)
    for path in sorted(glob.glob("assets/dictionary/*.json")):
        if os.path.basename(path) == out_name:
            continue
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
        if not isinstance(data, list):
            continue
        for entry in data:
            if not isinstance(entry, dict):
                continue
            word = str(entry.get("word") or "").strip()
            if word:
                merged[word.lower()] = entry
    return merged


def main() -> int:
    merged = load_merged()
    translated = {w: e for w, e in merged.items() if urdu_glosses(e)}
    generated: list[dict] = []
    for word, entry in sorted(merged.items()):
        if word in translated:
            continue
        if not re.fullmatch(r"[a-z][a-z' -]*", word):
            continue
        if not str(entry.get("englishDefinition") or "").strip():
            continue
        for lemma in lemma_candidates(word):
            source = translated.get(lemma)
            if source is None:
                continue
            out = dict(entry)
            out["urduMeanings"] = urdu_glosses(source)
            out["urduDerivedFrom"] = lemma
            generated.append(out)
            break

    with open(OUT_PATH, "w", encoding="utf-8") as handle:
        json.dump(generated, handle, ensure_ascii=False, indent=2)
        handle.write("\n")
    print(f"wrote {len(generated)} entries to {OUT_PATH}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
