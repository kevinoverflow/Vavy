"""Offline checks for the research importer and tone-independent aligner."""
import tempfile
import unittest
from pathlib import Path

import numpy as np

from align_vietmdd import align, base
from vietmdd import phones, select, speaker


class DatasetTests(unittest.TestCase):
    def test_tone_invariance(self):
        self.assertEqual(base("đầu đậu"), "đâu đâu")
        vocab = {"m": 0, "a": 1, "à": 2, "á": 3, "|": 4, "<pad>": 5}
        labels = [5]*4 + [0, 5, 2] + [5]*6 + [4] + [5]*5 + [0, 5, 3] + [5]*4
        scores = np.full((len(labels), len(vocab)), -20.0)
        scores[np.arange(len(labels)), labels] = 0
        bounds = align(["mà", "má"], scores, vocab)
        self.assertEqual(bounds, align(["má", "mà"], scores, vocab))
        self.assertTrue(bounds[0][0] < bounds[0][1] <= bounds[1][0] < bounds[1][1])
        self.assertIsNone(align(["má", "má"], scores[:2], vocab))

    def test_only_same_base_is_rated(self):
        self.assertEqual(phones("m a _2 t_h a t _5b"), [("m a", "_2"), ("t_h a t", "_5b")])
        self.assertEqual(phones("m a"), [])
        self.assertEqual(speaker("group_15-4"), speaker("group_12_4"))
        with tempfile.TemporaryDirectory() as d:
            folder = Path(d)
            header = "Path,Canonical,Transcript\n"
            (folder / "train.csv").write_text(header + "A_1-2,m a _1 m a _2 m a _3,m a _1 m a _5a b a _3\n")
            test = folder / "test_fix.csv"
            test.write_text(header + "B_1-3,m a _5a,m a _5b\nB_2-3,m a _1,m a _1 m a _2\n")
            files = {f: f for f in ["A_1-2", "B_1-3", "B_2-3", "A_2-2"]}
            selected = select(folder, files)
            labels = {r["path"]: r["labels"] for r in selected}
            self.assertEqual(labels, {"A_1-2": [True, False, None], "B_1-3": [True]})
            test.write_text(header + "A_2-2,m a _1,m a _1\n")
            with self.assertRaisesRegex(ValueError, "overlap"):
                select(folder, files)


if __name__ == "__main__":
    unittest.main()
