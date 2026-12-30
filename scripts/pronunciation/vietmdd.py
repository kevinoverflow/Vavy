"""Reproduce the VietMDD research subset. Keep audio and speaker metadata outside the app."""
import argparse
import collections
import csv
import html
import json
from pathlib import Path
import random
import re
import subprocess
import unicodedata
import wave
from concurrent.futures import ThreadPoolExecutor

FOLDERS = {
    "1VXDx829AkBze0lhLmmNzuew4ls5LhaY5": "",
    "1dvQj5_Npq9qKTtBEfgsz0yl8CQtp1Pt5": "đông_",
    "1uG6eFVOgaGI-iVEj4gNZEtv9ezw7bc0b": "thành_",
    "1x3zEVFTRwU04BzKYnGnR0yEjM_IIyDoI": "tú_",
    "1hyulmmOxDf0vJ-UBmcf37CkOXTC7ysQ0": "tuyến_",
}


def fetch(url, dest):
    if dest.exists():
        return True
    temp = dest.with_suffix(".partial")
    result = subprocess.run(["curl", "-fsSL", "--max-time", "50", "--retry", "1",
                             "--output", str(temp), url])
    if result.returncode:
        return False
    if dest.suffix == ".wav":
        try:
            with wave.open(str(temp)) as audio:
                if (audio.getframerate(), audio.getsampwidth(), audio.getnchannels()) != (16000, 2, 1):
                    return False
        except (wave.Error, EOFError):
            return False
    temp.replace(dest)
    return True


def sources(folder):
    for name in ("train.csv", "test_fix.csv", "syl_to_phoneme.dict"):
        url = "https://raw.githubusercontent.com/VietMDDDataset/VietMDD/main/" + name
        if not fetch(url, folder / name):
            raise RuntimeError(name)
    files = {}
    for fid, prefix in FOLDERS.items():
        dest = folder / ("all" + fid + ".html")
        if not fetch("https://drive.google.com/embeddedfolderview?id=" + fid, dest):
            raise RuntimeError(fid)
        entries = re.findall(r'file/d/([\w-]+)/view[^<]*>.*?flip-entry-title">([^<]+)\.wav', dest.read_text())
        if not entries:
            raise ValueError("No audio links in folder")
        for key, name in entries:
            path = prefix + unicodedata.normalize("NFC", html.unescape(name))
            files[path] = key
    return files


def phones(sequence):
    result, base = [], []
    for token in sequence.split():
        if re.fullmatch("_[1-6][ab]?", token):
            if not base:
                return []
            result.append((" ".join(base), token))
            base = []
        else:
            base.append(token)
    return result if not base else []


def speaker(path):
    # Kindergarten file names end with the reader index. Retain the authors' split
    # even where the filenames alone cannot establish unique speaker identities.
    fields = re.split("[_-]", path)
    if len(fields) == 3:
        return fields[0] + ":" + fields[-1]
    return fields[0]


def select(folder, files):
    rng = random.Random(2026)
    picked = []
    for split in ("train", "test_fix"):
        ordinary = collections.defaultdict(list)
        errors = []
        with (folder / (split + ".csv")).open() as fp:
            for r in csv.DictReader(fp):
                path = unicodedata.normalize("NFC", r["Path"])
                expected, heard = [phones(r[k]) for k in ("Canonical", "Transcript")]
                if not heard or len(expected) != len(heard) or path not in files:
                    continue
                labels = [a[1][1] == b[1][1] if a[0] == b[0] else None for a, b in zip(expected, heard)]
                record = dict(id=files[path], speaker=speaker(path), path=path, expected=expected,
                              heard=heard, labels=labels, holdout=split == "test_fix")
                if False in labels:
                    errors.append(record)
                elif True in labels:
                    ordinary[record["speaker"]].append(record)
        print(split, "tone-error utterances", len(errors), "matched tones pool", sum(map(len, ordinary.values())))
        picked.extend(errors)
        for group in ordinary.values():
            picked.extend(rng.sample(group, min(5, len(group))))
    rng.shuffle(picked)
    for field in ("speaker", "path", "id"):
        train, test = [{r[field] for r in picked if r["holdout"] == split} for split in (False, True)]
        if train & test:
            raise ValueError("Split overlap for " + field)
    return picked


def download(folder):
    folder.mkdir(exist_ok=True, parents=True)
    records = select(folder, sources(folder))
    audio_dir = folder / "audio"
    audio_dir.mkdir(exist_ok=True)
    (folder / "subset.json").write_text(json.dumps(records, ensure_ascii=False))
    print("Selected", len(records), "utterances", flush=True)

    def get(row):
        return fetch("https://drive.usercontent.google.com/download?id=" + row["id"] + "&export=download",
                     audio_dir / (row["id"] + ".wav"))

    with ThreadPoolExecutor(max_workers=4) as pool:
        ok = 0
        for i, done in enumerate(pool.map(get, records), 1):
            ok += done
            if i % 25 == 0:
                print(i, "attempts,", ok, "downloaded", flush=True)
            if i >= 10 and ok < i / 2:
                raise RuntimeError("Too many download failures")
        print(ok, "available")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    download(parser.parse_args().folder)
