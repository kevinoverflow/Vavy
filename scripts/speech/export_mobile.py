"""Convert the local Speech Test Turbo checkpoint to Vavy's offline iOS assets."""
import argparse
import hashlib
import importlib.util
import json
import shutil
import tempfile
import unicodedata
from pathlib import Path

import numpy as np
import onnx
from onnx import helper, numpy_helper
from sea_g2p import G2P
from tokenizers import Tokenizer


def backbone(source, output):
    # Both graphs use the same linear projections but different initializer names.
    # Quantize per output channel once and keep the shared file below 100 MiB.
    offsets = {}
    for graph in ("vieneu_prefill", "vieneu_decode_step"):
        model = onnx.load(source / (graph + ".onnx"))
        weights = {t.name: t for t in model.graph.initializer if len(t.dims) == 2}
        filename = "VieNeuBackbone.data"
        with (output / filename).open("wb" if not offsets else "rb") as stream:
            for node in model.graph.node:
                if node.op_type != "MatMul" or node.input[1] not in weights:
                    continue
                weight = weights.pop(node.input[1])
                matrix = numpy_helper.to_array(weight)
                scale = np.maximum(abs(matrix).max(axis=0) / 127, 1e-10).astype("float32")
                quant = np.rint(matrix / scale).astype(np.int8)
                raw = quant.tobytes()
                if graph == "vieneu_prefill":
                    offsets[hashlib.sha256(raw).digest()] = stream.tell()
                    stream.write(raw)
                offset = offsets[hashlib.sha256(raw).digest()]
                weight.CopyFrom(numpy_helper.from_array(quant, weight.name))
                onnx.external_data_helper.set_external_data(weight, filename, offset, len(raw))
                weight.ClearField("raw_data")
                name = weight.name + ".scale"
                model.graph.initializer.append(numpy_helper.from_array(scale, name))
                node.op_type = "DynamicQuantizeMatMul"
                node.domain = "com.microsoft"
                node.input.append(name)
        assert not weights and len(offsets) == 84
        model.opset_import.append(helper.make_opsetid("com.microsoft", 1))
        (output / (graph + ".onnx")).write_bytes(model.SerializeToString())


def embeddings(source, output):
    heads = np.load(source / "vieneu_v3_heads.npz")
    text, audio = heads["text_emb"], heads["audio_emb"]
    assert text.shape == (419, 768) and audio.shape == (16, 1024, 768)
    with (output / "VieNeuHeads.bin").open("wb") as stream:
        text.astype("<f4").tofile(stream)
        audio.astype("<f4").tofile(stream)

    package = Path(importlib.util.find_spec("vieneu").origin).parent
    presets = json.loads((package / "assets/voices_v3_turbo.json").read_text())["presets"]
    for name, file in [("Mỹ Duyên", "MyDuyen"), ("Đoan Trang", "DoanTrang")]:
        preset = presets[name]
        vec = np.asarray(preset["speaker_emb"], np.float32) @ heads["xvec_w"].T + heads["xvec_b"]
        vec = (vec - vec.mean()) / np.sqrt(vec.var() + float(heads["xvec_ln_eps"]))
        anchor = vec * heads["xvec_ln_w"] + heads["xvec_ln_b"]
        codes = np.array(preset["codes"])
        reference = text[7]
        for ch in range(16):
            reference = reference + audio[ch, codes[:, ch]]
        np.vstack((anchor, reference + anchor)).astype("<f4").tofile(output / (file + ".bin"))


def syllables():
    # Cover tone-bearing vowels in both modern and traditional spellings (hoà/hòa).
    initials = [""] + "b c ch d đ g gh gi h k kh l m n ng ngh nh p ph q qu r s t th tr v x".split()
    rhymes = """
    a ai ao au ay am an ang anh ach ac ap at ăc ăm ăn ăng ăp ăt
    âc âm ân âng âp ât âu ây e ec em en eng eo ep et ê êch êm ên ênh êp êt êu
    i ia ich im in inh ip it iu iêc iêm iên iêng iêp iêt iêu
    o oa oai oam oan oang oanh oach oac oao oap oat oay oăc oăm oăn oăng oăt
    oc oe oen oeo oet oi om on ong ooc oong op ot ô ôc ôi ôm ôn ông ôp ôt ơ ơi ơm ơn ơp ơt
    u ua uân uâng uât uây uê uêch uên uênh uêt ui um un ung up ut uc uôc uôi uôm uôn uông uôt
    uy uya uych uynh uyp uyt uyu uyên uyêt ư ưa ưc ưi ưu ưm ưn ưng ưt
    ươc ươi ươm ươn ương ươp ươt ươu y yêm yên yêng yêt yêu
    """.split()
    for onset in initials:
        for rhyme in rhymes:
            for i, char in enumerate(rhyme):
                if char not in "aăâeêioôơuưy":
                    continue
                for tone in "\u0301\u0323" if rhyme.endswith(("c", "ch", "p", "t")) else ["", *"\u0301\u0323\u0300\u0309\u0303"]:
                    yield unicodedata.normalize("NFC", onset + rhyme[:i+1] + tone + rhyme[i+1:])


def lexicon(source, output):
    g2p = G2P(lang="vi")
    tokenizer = Tokenizer.from_file(str(source / "tokenizer.json"))
    words = set(syllables())
    words.update("abcdefghijklmnopqrstuvwxyzđăâêôơư")
    words.update("vavy wifi internet email laptop taxi bus pizza facebook google iphone online smartphone".split())
    words.update("pound gram alo grab andy km robot gym chill zalo violin atm size lisa cd lala netflix "
                 "spaghetti karaoke canada ronaldo tivi speak jean berlin munich yamada".split())
    words.update(".,!?;:")
    words = sorted(words)
    lex = {}
    for word, phones in zip(words, g2p.convert(words), strict=True):
        # Exclude nonsense combinations that the G2P tries to spell out letter by letter.
        if not phones or len(phones) > 22:
            continue
        lex[word] = [tokenizer.encode(p, add_special_tokens=False).ids for p in (phones, " " + phones)]
    (output / "VieNeuLexicon.json").write_text(json.dumps(lex, ensure_ascii=False, separators=(",", ":")))
    print(f"Exported {len(lex)} pronunciations")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--models", type=Path, default=Path("../speech-test/local/models"))
    parser.add_argument("--output", type=Path, default=Path("Vavy/Resources/Speech"))
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    source = args.models / "pnnbao-ump--VieNeu-TTS-v3-Turbo/onnx_update"
    codec = args.models / "OpenMOSS-Team--MOSS-Audio-Tokenizer-Nano-ONNX"
    # The speech-test mirror uses hard links. ONNX requires standalone external data.
    with tempfile.TemporaryDirectory() as tmp:
        for name in ("vieneu_backbone_shared.data", "vieneu_prefill.onnx", "vieneu_decode_step.onnx"):
            shutil.copyfile(source / name, Path(tmp) / name)
        backbone(Path(tmp), args.output)
    embeddings(source, args.output)
    lexicon(source, args.output)
    for folder, name in [(source, "vieneu_acoustic_cached.onnx"),
                         (codec, "moss_audio_tokenizer_decode_full.onnx"),
                         (codec, "moss_audio_tokenizer_decode_shared.data")]:
        shutil.copyfile(folder / name, args.output / name)
