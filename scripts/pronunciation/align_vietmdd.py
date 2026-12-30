"""Isolate syllables using tone-independent CTC alignment. Never generates correctness labels."""
from collections import Counter, defaultdict
from pathlib import Path
import argparse
import hashlib
import json
import unicodedata
import wave

import numpy as np
import torch
from transformers import Wav2Vec2ForCTC


def base(word):
    # Preserve vowel quality marks such as breve, horn and circumflex.
    return unicodedata.normalize("NFC", "".join(c for c in unicodedata.normalize("NFD", word)
                                             if c not in "\u0300\u0301\u0303\u0309\u0323"))


def align(words, logp, vocab):
    """Align the best path through a blank-interleaved transcript, pooling spelling variants by tone."""
    blank = vocab["<pad>"]
    ids = defaultdict(list)
    for symbol, idx in vocab.items():
        ids[base(symbol)].append(idx)
    text = "|".join(base(w) for w in words)
    if any(not ids[c] for c in text):
        return
    likelihood = {c: np.logaddexp.reduce(logp[:, ids[c]], axis=1) for c in set(text)}
    states = np.empty((len(logp), len(text)*2+1), dtype=np.float32)
    states[:, ::2] = logp[:, blank, None]
    states[:, 1::2] = np.stack([likelihood[c] for c in text], axis=1)
    # Repeated letters must visit an intervening blank.
    skip = np.zeros(states.shape[1], dtype=bool)
    skip[3::2] = [a != b for a, b in zip(text, text[1:])]
    score = np.full(states.shape[1], -np.inf)
    score[0] = 0
    prev = np.zeros_like(states, dtype=np.int8)
    for frame, emissions in enumerate(states):
        move = np.roll(score, 1)
        move[0] = -np.inf
        jump = np.where(skip, np.roll(score, 2), -np.inf)
        choices = np.stack([score, move, jump])
        prev[frame] = choices.argmax(axis=0)
        score = emissions + choices.max(axis=0)
    state = len(score) - 2 + score[-2:].argmax()
    if not np.isfinite(score[state]):
        return
    frames = [[] for _ in text]
    for t in reversed(range(len(logp))):
        if state % 2:
            frames[state // 2].append(t)
        state -= prev[t, state]
    centers = [np.mean(f) * .02 + .0125 for f in frames]
    positions = [0] + [i + 1 for i, c in enumerate(text) if c == "|"]
    bounds = []
    for i, start in enumerate(positions):
        stop = start + len(words[i])
        first, last = centers[start], centers[stop-1]
        left = max(first - .14, (centers[start-2]+first)/2 if i else 0)
        right = min(last + .14, (last+centers[stop+1])/2 if i+1 < len(words) else np.inf)
        bounds.append((round(left*16000), round(right*16000)))
    return bounds


def prepare(folder, checkpoint):
    vocab = json.loads((checkpoint / "vocab.json").read_text())
    model = Wav2Vec2ForCTC.from_pretrained(checkpoint, local_files_only=True, weights_only=True).eval()
    torch.set_num_threads(3)
    words = {}
    for entry in (folder / "syl_to_phoneme.dict").read_text().splitlines():
        spelling, phones = entry.split("|")
        words.setdefault(phones.strip(), unicodedata.normalize("NFC", spelling))
    clips = folder / "clips"
    clips.mkdir(exist_ok=True)
    records = json.loads((folder / "subset.json").read_text())
    ratings, counts, seen = [], Counter(), {}
    for idx, row in enumerate(records):
        if idx % 50 == 0:
            print(idx, "of", len(records), flush=True)
        path = folder / "audio" / (row["id"] + ".wav")
        split = "test" if row["holdout"] else "train"
        if not path.exists():
            raise FileNotFoundError(path)
        with wave.open(str(path)) as f:
            pcm = f.readframes(f.getnframes())
        digest = hashlib.sha256(pcm).digest()
        if seen.setdefault(digest, split) != split:
            raise ValueError("Identical audio across splits")
        observed = [words[" ".join(pair)] for pair in row["heard"]]
        x = np.frombuffer(pcm, "<i2").astype("float32")
        x = (x - x.mean()) / max(1, x.std())
        with torch.inference_mode():
            logp = model(torch.from_numpy(x)[None]).logits[0].log_softmax(-1).numpy()
        bounds = align(observed, logp, vocab)
        if bounds is None:
            counts["unaligned"] += 1
            continue
        counts[split + " utterances"] += 1
        for i, (start, end) in enumerate(bounds):
            accepted = row["labels"][i]
            if accepted is None:
                counts["changed base"] += 1
                continue
            file = f"clips/{idx:04}-{i:02}.wav"
            with wave.open(str(folder / file), "wb") as w:
                w.setparams((1, 2, 16000, 0, "NONE", ""))
                w.writeframes(pcm[start*2:end*2])
            expected = words[" ".join(row["expected"][i])]
            # Evaluate the six-tone written distinction, without inferring the child's accent.
            ratings.append(dict(file=file, speaker=row["speaker"], expected=expected,
                                dialect="north", accepted=accepted, holdout=row["holdout"]))
            counts[split + (" matches" if accepted else " errors")] += 1
    print(counts)
    (folder / "ratings.json").write_text(json.dumps(ratings, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("checkpoint", type=Path)
    args = parser.parse_args()
    prepare(args.folder, args.checkpoint)
