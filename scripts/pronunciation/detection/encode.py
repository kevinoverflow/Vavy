"""Frozen encoder for isolated 16 kHz clips. Never passes expected text or labels to the network."""
import argparse
import hashlib
import json
from pathlib import Path
import unicodedata
import wave

import numpy as np
import torch
from transformers import Wav2Vec2ForCTC

REVISION = "69e9000591623e5a4fc2f502407860bcdc0de0b2"
CHECKPOINT = (Path.home() / ".cache/huggingface/hub/models--nguyenvulebinh--wav2vec2-base-vietnamese-250h"
              / "snapshots" / REVISION)
MARKS = ["", "\u0300", "\u0309", "\u0303", "\u0301", "\u0323"]


def tone(letter):
    return next((MARKS.index(c) for c in unicodedata.normalize("NFD", letter) if c in MARKS), 0)


class Encoder:
    def __init__(self, path):
        if path.name != REVISION:
            raise ValueError(f"Expected local Hugging Face snapshot {REVISION}")
        torch.set_num_threads(3)
        self.model = Wav2Vec2ForCTC.from_pretrained(path, local_files_only=True, weights_only=True).eval()
        vocab = json.loads((path / "vocab.json").read_text())
        self.groups = [[idx for c, idx in vocab.items()
                        if unicodedata.normalize("NFD", c)[0] in "aeiouy" and tone(c) == t]
                       for t in range(6)]

    @torch.inference_mode()
    def features(self, file):
        with wave.open(str(file)) as f:
            if (f.getframerate(), f.getsampwidth(), f.getnchannels()) != (16000, 2, 1):
                raise ValueError("Expected 16 kHz mono PCM16")
            audio = f.readframes(f.getnframes())
        x = np.frombuffer(audio, "<i2").astype(np.float32)
        if len(x) < 400:
            raise ValueError("Too short")
        # Give word edges a little room. No neighboring syllables or prompt.
        x = np.pad(x, 1600)
        x = (x - x.mean()) / max(1.0, x.std())
        output = self.model(torch.from_numpy(x)[None], output_hidden_states=True)
        interior = slice(5, -5) if output.logits.size(1) > 11 else slice(None)
        features = {}
        for layer in (4, 8, 11):
            states = output.hidden_states[layer][0, interior]
            features[f"h{layer}"] = states.mean(dim=0).numpy()
        logits = output.logits[0, interior]
        evidence = torch.stack([torch.logsumexp(logits[:, ids], dim=-1) for ids in self.groups], dim=-1)
        # Compare the six vowel-tone alternatives at the strongest vowel frames.
        weight = (torch.logsumexp(evidence, dim=-1) - logits.logsumexp(-1)).softmax(dim=0)
        features["vowel"] = (weight[:, None] * evidence.softmax(-1)).sum(dim=0).numpy()
        return features, hashlib.sha256(audio).hexdigest()


def encode(folder, checkpoint, split):
    labels = json.loads((folder / "ratings.json").read_text())
    files = [r["file"] for r in labels if r["holdout"] == (split == "test")]
    encoder = Encoder(checkpoint)
    data = {}
    for i, file in enumerate(files):
        values, digest = encoder.features(folder / file)
        for key, value in {**values, "digest": digest}.items():
            data.setdefault(key, []).append(value)
        if (i + 1) % 250 == 0:
            print(split, i+1, "/", len(files), flush=True)
    np.savez(folder / f"encoder-{split}.npz", files=files, revision=REVISION, **data)
    print(split, len(files), "encoded")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("corpus", type=Path)
    p.add_argument("split", choices=["train", "test"])
    p.add_argument("--checkpoint", type=Path, default=CHECKPOINT)
    args = p.parse_args()
    encode(args.corpus, args.checkpoint, args.split)
