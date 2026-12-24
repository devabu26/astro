#!/usr/bin/env python3
"""Generate compact translation completion metadata from Qt Linguist TS files."""

import argparse
import json
import os
import xml.etree.ElementTree as ET


def catalogue_progress(path):
    root = ET.parse(path).getroot()
    active = []
    for message in root.findall(".//message"):
        translation = message.find("translation")
        if translation is None:
            continue
        if translation.get("type") in ("obsolete", "vanished"):
            continue
        active.append(translation)

    total = len(active)
    translated = 0
    for message in root.findall(".//message"):
        translation = message.find("translation")
        if translation is None:
            continue
        if translation.get("type") in ("obsolete", "vanished", "unfinished"):
            continue

        source = message.findtext("source", default="").strip()
        variants = translation.findall("numerusform")
        if variants:
            variant_texts = ["".join(v.itertext()).strip() for v in variants]
            # A plural translation is complete only when every required form
            # is present, and counts as translated only when at least one
            # form differs from the source text.
            complete = all(variant_texts)
            changed = any(value != source for value in variant_texts if value)
        else:
            value = "".join(translation.itertext()).strip()
            complete = bool(value)
            changed = bool(value) and value != source

        if complete and changed:
            translated += 1

    percent = int((translated * 100 + total / 2) / total) if total else 0
    return {"translated": translated, "total": total, "percent": percent}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--directory", required=True)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()

    progress = {}
    for root, _, files in os.walk(args.directory):
        for filename in files:
            if not (filename.startswith("qml_") and filename.endswith(".ts")):
                continue
            path = os.path.join(root, filename)
            code = filename[len("qml_"):-len(".ts")]
            progress[code] = catalogue_progress(path)

    os.makedirs(os.path.dirname(args.output), exist_ok=True)
    with open(args.output, "w", encoding="utf-8") as output:
        json.dump(progress, output, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        output.write("\n")


if __name__ == "__main__":
    main()
