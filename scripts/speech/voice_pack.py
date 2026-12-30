"""Build the Vavy offline speech pack from speech-test and the same VieNeu model."""
import argparse
import hashlib
import json
import re
from pathlib import Path
import subprocess
import tempfile
import unicodedata
import wave

ROOT = Path(__file__).resolve().parents[2]
VOICES = ("Mỹ Duyên", "Đoan Trang")
PREVIEW = "Xin chào! Chúc bạn học tốt."


def key(text):
    return unicodedata.normalize("NFC", " ".join(text.lower().split()))


def prompts():
    yield PREVIEW
    for path in sorted((ROOT / "Vavy/Resources/Lessons").glob("*.json")):
        for activity in json.loads(path.read_text())["activities"]:
            if activity["type"] == "toneExplorer":
                yield from (row["word"] for row in activity["words"])
            for q in activity.get("questions", []):
                if q.get("audio"):
                    yield q["audio"]
            for row in activity.get("cards", []) + activity.get("phrases", []):
                for field in ("vi", "south", "example"):
                    if row.get(field):
                        yield row[field]
            for turn in activity.get("turns", []):
                for role in ("partner", "user"):
                    yield turn[role]["vi"]
            if activity.get("roleplay", {}).get("opening"):
                yield activity["roleplay"]["opening"]
            for item in activity.get("items", []):
                if activity["type"] == "spotError":
                    words = item["words"][:]
                    words[item["index"]] = item["correct"]
                    yield " ".join(words) + item.get("punct", "")
                else:
                    yield item["vi"]

    # Include the static alphabet labels and example words from Vavy's single source.
    alphabet = (ROOT / "Vavy/Models/Alphabet.swift").read_text()
    yield from re.findall(r'(?:name|example): "([^"]+)"', alphabet)


def load_model(mirror, threads):
    # Reuse the bench's local ONNX mirror, where graph weights are real files.
    import huggingface_hub

    def local(repo_id, filename, *args, subfolder=None, **kwargs):
        path = mirror / repo_id.replace("/", "--") / (subfolder or "") / filename
        if not path.is_file():
            raise FileNotFoundError(path)
        return str(path)

    huggingface_hub.hf_hub_download = local
    from vieneu import Vieneu
    return Vieneu(mode="v3turbo", backend="onnx", threads=threads)


def benchmark(folder):
    matches = {}
    for path in sorted(folder.glob("*.wav.json")):
        row = json.loads(path.read_text())
        if (row["model"] == "vieneu-turbo-local" and row["voice"] in VOICES
                and row.get("judge") and row.get("ser") == 0 and row.get("toneErr") == 0
                and path.with_suffix("").is_file()):
            matches[row["voice"], key(row["input"])] = path.with_suffix("")
    return matches


def tasks(args):
    matches = benchmark(args.bench / "out")
    texts = {key(t): t for t in prompts()}
    for word, text in texts.items():
        for voice in VOICES:
            digest = hashlib.sha256((voice + "|" + word).encode()).hexdigest()[:24]
            filename = digest + ".wav"
            wav = args.work / "reviewed" / filename
            if not wav.is_file():
                wav = matches.get((voice, word), args.work / filename)
            yield voice, word, text, wav


def render(args):
    import numpy as np
    args.work.mkdir(exist_ok=True, parents=True)
    jobs = [job for job in tasks(args) if job[3].parent == args.work][args.index::args.workers]
    print("Rendering", len(jobs), "new lines", flush=True)
    model = load_model(args.bench / "local/models", args.threads)
    for i, (voice, word, text, wav) in enumerate(jobs):
        if wav.is_file():
            continue
        pcm = np.asarray(model.infer(text, voice=voice)).flatten()
        if not np.all(np.isfinite(pcm)) or np.max(np.abs(pcm)) < 0.01:
            raise ValueError(f"Bad audio for {text}")
        temp = wav.with_suffix(".tmp")
        with wave.open(str(temp), "wb") as w:
            w.setparams((1, 2, model.sample_rate, 0, "NONE", ""))
            w.writeframes((np.clip(pcm, -1, 1) * 32767).astype("<i2").tobytes())
        temp.replace(wav)
        if i % 50 == 0:
            print(i, "/", len(jobs), flush=True)


def encode(wav, cache):
    # Reuse unchanged encodings when rebuilding after a lesson edit or reviewing retakes.
    cached = cache / (hashlib.sha256(wav.read_bytes()).hexdigest() + ".mp3")
    if not cached.exists():
        encoded = subprocess.check_output([
            "lame", "--silent", "--resample", "24", "-m", "m", "-b", "56", str(wav), "-"
        ])
        if len(encoded) < 700:
            raise ValueError(f"Empty clip: {wav}")
        temp = cached.with_suffix(".tmp")
        temp.write_bytes(encoded)
        temp.replace(cached)
    return cached.read_bytes()


def pack(args):
    # Store complete, independently playable MP3s. One memory-mapped resource avoids
    # thousands of build inputs and doesn't require decoding a full lesson to seek.
    destination = ROOT / "Vavy/Resources/Speech"
    destination.mkdir(parents=True, exist_ok=True)
    cache = args.work / "mp3-24k-56"
    cache.mkdir(parents=True, exist_ok=True)
    index = {name: {} for name in VOICES}
    with tempfile.TemporaryDirectory(dir=destination) as folder:
        blob = Path(folder) / "VieNeu.audio"
        with blob.open("wb") as stream:
            for voice, word, _, wav in tasks(args):
                if not wav.is_file():
                    raise FileNotFoundError(f"Render missing line first: {voice} / {word}")
                encoded = encode(wav, cache)
                index[voice][word] = [stream.tell(), len(encoded)]
                stream.write(encoded)
        manifest = blob.with_suffix(".json")
        manifest.write_text(json.dumps(index, ensure_ascii=False, separators=(",", ":"), sort_keys=True))
        print(len(index[VOICES[0]]), "prompts per voice,", blob.stat().st_size, "bytes")
        blob.replace(destination / blob.name)
        manifest.replace(destination / manifest.name)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["render", "pack"])
    parser.add_argument("work", type=Path)
    parser.add_argument("--bench", type=Path, default=ROOT.parent / "speech-test")
    parser.add_argument("--threads", type=int, default=2)
    parser.add_argument("--workers", type=int, default=1)
    parser.add_argument("--index", type=int, default=0)
    args = parser.parse_args()
    if not 0 <= args.index < args.workers:
        parser.error("Expected 0 <= index < workers")
    if args.action == "render":
        render(args)
    else:
        pack(args)

