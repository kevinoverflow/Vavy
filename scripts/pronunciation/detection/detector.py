"""Train on heard tones and calibrate only on speaker-held-out training predictions."""
import argparse
import json
import subprocess
import unicodedata
from pathlib import Path

import numpy as np
from sklearn.linear_model import LogisticRegression
from sklearn.preprocessing import StandardScaler
from sklearn.metrics import roc_auc_score

from encode import CHECKPOINT, REVISION, Encoder, tone

TONES = ["ngang", "huyền", "hỏi", "ngã", "sắc", "nặng"]
BUDGET = 0.14
MODEL = "HeardTone.mlmodel"


def load(folder, split):
    eligible = json.loads((folder / f"eligible-{split}.json").read_text())
    labels = json.loads((folder / "ratings.json").read_text())
    sources = json.loads((folder / "subset.json").read_text())
    split_rows = [r for r in labels if r["holdout"] == (split == "test")]
    rows = {r["file"]: r for r in split_rows}
    names = [e["file"] for e in eligible]
    with np.load(folder / f"encoder-{split}.npz") as z:
        lookup = {name: i for i, name in enumerate(z["files"])}
        if (z["revision"] != REVISION or lookup.keys() != rows.keys()
                or len(rows) != len(split_rows) or len(lookup) != len(z["files"])
                or not names or len(set(names)) != len(names)):
            raise ValueError("Check encoder revision, split and duplicate recordings")
        idx = [lookup[name] for name in names]
        features = {key: z[key][idx] for key in ("h4", "h8", "h11", "vowel")}
        digests = set(z["digest"])
    data = []
    for name in names:
        row = rows[name]
        i, j = map(int, Path(name).stem.split("-"))
        source = sources[i]
        base, expected = source["expected"][j]
        sound, heard = source["heard"][j]
        target, actual = int(expected[1])-1, int(heard[1])-1
        if (base != sound or not 0 <= actual < 6 or tone(row["expected"]) != target
                or (target == actual) != row["accepted"] or row["speaker"] != source["speaker"]
                or row["holdout"] != source["holdout"]):
            raise ValueError(f"Inconsistent label for {name}")
        data.append((target, actual, row["speaker"]))
    target, actual, speakers = map(np.array, zip(*data))
    return features, target, actual, speakers, digests, eligible


def matrix(features, layers):
    return np.concatenate([features[k] for k in layers], axis=-1).astype(np.float64)


def fit(x, y, c):
    scaler = StandardScaler().fit(x)
    model = LogisticRegression(C=c, max_iter=500).fit(scaler.transform(x), y)
    if len(model.classes_) != 6 or max(model.n_iter_) >= model.max_iter:
        raise ValueError("Incomplete fit")
    # Fold standardization into the affine layer so export needs only raw features.
    weights = model.coef_ / scaler.scale_
    return weights, model.intercept_ - weights @ scaler.mean_


def folds(speakers):
    assignment = {s: i % 5 for i, s in enumerate(sorted(set(speakers)))}
    return np.array([assignment[s] for s in speakers])


def out_of_fold(x, actual, speakers, c):
    from scipy.special import softmax
    fold = folds(speakers)
    scores = np.empty((len(x), 6))
    for k in range(5):
        val = fold == k
        w, b = fit(x[~val], actual[~val], c)
        scores[val] = softmax(x[val] @ w.T + b, axis=1)
    return scores


def calibrate(scores, target, actual, per_tone):
    # A tie at the cutoff is accepted. Never exceed the budget on calibration clips.
    correct = target == actual
    selected = scores[np.arange(len(scores)), target]
    thresholds = []
    for t in range(6):
        group = correct & (target == t) if per_tone else correct
        values = np.sort(selected[group])
        thresholds.append(float(values[int(len(values)*BUDGET)]))
    return np.array(thresholds)


def combined(pitch, heard, rule):
    # Strong pitch mismatches stand. The encoder can rescue only borderline pitch calls.
    return ((heard < rule["low"]) | (pitch < rule["floor"])
            | ((pitch < rule["pitch"]) & (heard < rule["high"])))


def calibrate_combination(entries, heard, correct):
    pitch = np.array([e["baselineScore"] for e in entries])
    prior = np.array([not e["baselineMatch"] for e in entries])
    if not np.array_equal(prior, pitch < 0.44):
        raise ValueError("Expected v3 isolated pitch scores")
    # Reserve 10% of the previous false rejections for sampling variation.
    limit = int(0.90 * prior[correct].sum())
    best = None
    for low in (0.025, 0.05, 0.08, 0.10, 0.12, 0.15):
        for floor in (0.20, 0.25, 0.30, 0.35):
            forced = (heard < low) | (pitch < floor)
            remaining = limit - forced[correct].sum()
            if remaining < 0:
                continue
            middle = correct & ~forced & prior
            cutoff = np.sort(heard[middle])[remaining] if remaining < middle.sum() else 1.0
            rule = dict(low=low, floor=floor, pitch=0.44, high=float(cutoff))
            reject = combined(pitch, heard, rule)
            if np.any(~correct & prior & ~reject):
                continue
            hits = reject[~correct].sum()
            regressions = (correct & ~prior & reject).sum()
            rank = (hits, -regressions, -reject[correct].sum())
            if best is None or rank > best[0]:
                best = rank, rule
    if best is None:
        raise ValueError("No combined rule satisfies both constraints")
    rule = best[1]
    report("Pitch OOF", correct, prior)
    report("Combined OOF", correct, combined(pitch, heard, rule))
    return rule


def train(folder, output):
    features, target, actual, speakers, _, entries = load(folder, "train")
    correct = actual == target
    print(f"Training {len(target)} clips, {len(set(speakers))} speaker groups, {(~correct).sum()} errors")
    print(f"Five folds, false rejection budget {BUDGET:.0%}")
    best = None
    for layers in [["h4"], ["h8"], ["h11"], ["h4", "h8", "h11"], ["h4", "h8", "h11", "vowel"]]:
        x = matrix(features, layers)
        for c in (0.001, 0.01):
            scores = out_of_fold(x, actual, speakers, c)
            for per_tone in (False, True):
                thresholds = calibrate(scores, target, actual, per_tone)
                reject = scores < thresholds
                decision = reject[np.arange(len(target)), target]
                hits, cost = int(decision[~correct].sum()), int(decision[correct].sum())
                contrasts = int(reject[correct].sum()) - cost
                print("+".join(layers), c, "per-tone" if per_tone else "global",
                      f"caught {hits}, rejected {cost}/{correct.sum()}, alternatives caught {contrasts}/{5*correct.sum()}",
                      flush=True)
                rank = (hits, contrasts, -cost)
                if best is None or rank > best[0]:
                    best = rank, layers, c, per_tone, thresholds, scores
    _, layers, c, per_tone, thresholds, scores = best
    rule = calibrate_combination(entries, scores[np.arange(len(target)), target], correct)
    config = dict(combination=rule, layers=layers, C=c, revision=REVISION, tones=TONES, budget=BUDGET,
                  perTone=per_tone, thresholds=thresholds.tolist())
    print("Selected", json.dumps(config, ensure_ascii=False), flush=True)
    weights, bias = fit(matrix(features, layers), actual, c)
    output.mkdir(exist_ok=True, parents=True)
    export(output / MODEL, config, weights, bias)



def export(path, config, weights, bias):
    from coremltools.models import datatypes
    from coremltools.models.neural_network import NeuralNetworkBuilder
    from coremltools.models.utils import save_spec

    size = weights.shape[1]
    builder = NeuralNetworkBuilder([("features", datatypes.Array(size))],
                                   [("scores", datatypes.Array(6))])
    builder.add_inner_product("tone", weights, bias, size, 6, True, "features", "logits")
    builder.add_softmax("posterior", "logits", "scores")
    metadata = builder.spec.description.metadata
    metadata.shortDescription = "VietMDD isolated tone research head. Requires frozen encoder."
    metadata.versionString = "4"
    metadata.userDefined["config"] = json.dumps(config, ensure_ascii=False, sort_keys=True)
    save_spec(builder.spec, str(path))


def open_head(output):
    import coremltools as ct
    model = ct.models.MLModel(str(output / MODEL), compute_units=ct.ComputeUnit.CPU_ONLY)
    config = json.loads(model.user_defined_metadata["config"])
    if config["revision"] != REVISION or config["tones"] != TONES:
        raise ValueError("Wrong encoder or class order")
    return model, config


def predict(model, x):
    scores = np.asarray(model.predict({"features": x})["scores"]).reshape(6)
    if not np.all(np.isfinite(scores)) or not np.isclose(scores.sum(), 1):
        raise ValueError("Invalid scores")
    return scores


def score(output, syllable, file, checkpoint):
    syllable = unicodedata.normalize("NFC", syllable.lower())
    if len(syllable.split()) != 1 or not syllable.isalpha():
        raise ValueError("Expected one written Vietnamese syllable")
    model, config = open_head(output)
    root = Path(__file__).resolve().parents[3]
    pitch = subprocess.check_output(
        ["bash", root / "scripts/pronunciation/rich.sh", "score-raw",
         root / "experiments/vietmdd/rich/ToneFit-Isolated.mlmodel", syllable, file.resolve()],
        text=True).strip()
    if pitch.startswith("Abstain"):
        print(pitch)
        return
    pitch = float(pitch)
    features, _ = Encoder(checkpoint).features(file)
    scores = predict(model, matrix(features, config["layers"]))
    target = tone(syllable)
    reject = combined(pitch, scores[target], config["combination"])
    print(f"{TONES[target]} pitch {pitch:.5f}, encoder {scores[target]:.5f}",
          "mismatch" if reject else "match")


def report(title, correct, rejected):
    detected = rejected[~correct].sum()
    false_rejects = rejected[correct].sum()
    accuracy = (rejected[~correct].mean() + 1 - rejected[correct].mean()) / 2
    print(title, f"caught {detected}/{(~correct).sum()}, rejected {false_rejects}/{correct.sum()}, "
          f"balanced accuracy {accuracy:.2%}")


def paired(correct, before, after, groups):
    _, group = np.unique(groups, return_inverse=True)
    rng = np.random.default_rng(2026)
    n = group.max() + 1
    counts = rng.multinomial(n, np.full(n, 1/n), size=10000)
    for mask, label in ((~correct, "error detection"), (correct, "false rejection")):
        total = counts @ np.bincount(group[mask], minlength=n)
        change = after[mask].astype(int) - before[mask].astype(int)
        delta = counts @ np.bincount(group[mask], weights=change, minlength=n)
        valid = total > 0
        low, high = np.percentile(100 * delta[valid] / total[valid], [2.5, 97.5])
        print(label, f"change {100*change.mean():+.2f} pp, 95% speaker bootstrap "
              f"[{low:+.2f}, {high:+.2f}] pp ({valid.sum()} valid)")


def evaluate(folder, output):
    from scipy.special import softmax
    model, config = open_head(output)
    layers = config["layers"]
    f, target, actual, groups, hashes, entries = load(folder, "test")
    train_f, _, train_actual, train_groups, train_hashes, _ = load(folder, "train")
    if set(groups) & set(train_groups) or hashes & train_hashes:
        raise ValueError("Training/test overlap")
    x = matrix(f, layers)
    scores = np.array([predict(model, row) for row in x])
    w, b = fit(matrix(train_f, layers), train_actual, config["C"])
    reference = softmax(x @ w.T + b, axis=1)
    tolerance = np.abs(reference - scores).max()
    cutoff = np.asarray(config["thresholds"])
    correct = target == actual
    selected = scores[np.arange(len(scores)), target]
    pitch = np.array([e["baselineScore"] for e in entries])
    after = combined(pitch, selected, config["combination"])
    expected = combined(pitch, reference[np.arange(len(target)), target], config["combination"])
    if (tolerance > 1e-4 or not np.array_equal(scores < cutoff, reference < cutoff)
            or not np.array_equal(after, expected)):
        raise ValueError("Core ML disagrees with training implementation")
    print(f"Compiled Core ML vs refit max score difference {tolerance:.3g}, identical decisions")
    before = np.array([not e["baselineMatch"] for e in entries])
    if not np.array_equal(before, pitch < config["combination"]["pitch"]):
        raise ValueError("Wrong baseline cutoff")
    print(f"{len(target)} test clips, {len(set(groups))} groups, {len(set(groups[~correct]))} with errors")
    report("Isolated v3", correct, before)
    report("Encoder only", correct, selected < cutoff[target])
    report("Combined", correct, after)
    print(f"Encoder requested-tone ROC AUC {roc_auc_score(correct, selected):.4f}")
    print("Newly detected", sum(~correct & ~before & after), "newly missed", sum(~correct & before & ~after))
    print("Correct rescued", sum(correct & before & ~after), "newly rejected", sum(correct & ~before & after))
    paired(correct, before, after, groups)
    names, counts = np.unique(groups[~correct], return_counts=True)
    keep = groups != names[counts.argmax()]
    print(f"Excluding largest error group ({counts.max()} errors)")
    report("Isolated v3", correct[keep], before[keep])
    report("Combined", correct[keep], after[keep])
    print("Requested tone | caught v3 v4 total | rejected v3 v4 total")
    for t, name in enumerate(TONES):
        values = []
        for mask in (~correct & (target == t), correct & (target == t)):
            values.append(f"{before[mask].sum()} {after[mask].sum()} {mask.sum()}")
        print(name, *values, sep=" | ")
    success = after[~correct].sum() > before[~correct].sum() and after[correct].sum() <= before[correct].sum()
    print("More errors caught with no extra total false rejections:", success)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest="action", required=True)
    for action in ("train", "evaluate"):
        cmd = sub.add_parser(action)
        cmd.add_argument("corpus", type=Path)
        cmd.add_argument("output", type=Path)
    cmd = sub.add_parser("score")
    cmd.add_argument("output", type=Path)
    cmd.add_argument("syllable")
    cmd.add_argument("file", type=Path)
    cmd.add_argument("--checkpoint", type=Path, default=CHECKPOINT)
    args = p.parse_args()
    if args.action == "train":
        train(args.corpus, args.output)
    elif args.action == "evaluate":
        evaluate(args.corpus, args.output)
    else:
        score(args.output, args.syllable, args.file, args.checkpoint)

