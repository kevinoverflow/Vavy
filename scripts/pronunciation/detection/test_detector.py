"""Offline checks for the speaker split, threshold rules and classifier export math."""
import unittest
import unicodedata

import numpy as np
from scipy.special import softmax
from sklearn.linear_model import LogisticRegression
from sklearn.preprocessing import StandardScaler

from detector import calibrate, calibrate_combination, combined, fit, folds, tone


class Tests(unittest.TestCase):
    def test_tone_order(self):
        for i, word in enumerate(["ma", "mà", "mả", "mã", "má", "mạ"]):
            self.assertEqual(tone(word), i)
            self.assertEqual(tone(unicodedata.normalize("NFD", word)), i)
        self.assertEqual(tone("người"), 1)

    def test_speakers(self):
        groups = np.repeat(["d", "f", "b", "c", "a", "e"], 3)
        which = folds(groups)
        self.assertEqual(len(set(which)), 5)
        for k in range(5):
            self.assertTrue(set(groups[which == k]).isdisjoint(groups[which != k]))

    def test_budget_and_ties(self):
        scores = np.repeat(np.tile(np.arange(100) / 100, 6)[:, None], 6, axis=1)
        target = np.repeat(np.arange(6), 100)
        for per_tone in (False, True):
            cut = calibrate(scores, target, target, per_tone)
            np.testing.assert_allclose(cut, 0.14)
            self.assertEqual(np.count_nonzero(scores[:, 0] < cut[target]), 84)
        rule = dict(low=0.025, floor=0.2, pitch=0.44, high=0.8)
        pitch = np.array([0.19, 0.20, 0.30, 0.44, 0.90, 0.90])
        heard = np.array([1.00, 0.80, 0.79, 0.40, 0.02, 0.025])
        np.testing.assert_array_equal(combined(pitch, heard, rule), [1, 0, 1, 0, 1, 0])

    def test_constraints(self):
        pitch = np.array([0.35]*10 + [0.9]*10 + [0.1, 0.7])
        heard = np.array([0.99]*10 + [0.9]*10 + [0.99, 0.01])
        correct = np.arange(len(pitch)) < 20
        entries = [dict(baselineMatch=p >= 0.44, baselineScore=p) for p in pitch]
        rule = calibrate_combination(entries, heard, correct)
        rejected = combined(pitch, heard, rule)
        self.assertLessEqual(rejected[correct].sum(), 9)
        self.assertTrue(rejected[~correct].all())

    def test_affine_export(self):
        x = np.random.default_rng(42).standard_normal((120, 10)) + 2.0
        y = np.arange(len(x)) % 6
        w, b = fit(x, y, 0.01)
        z = StandardScaler().fit_transform(x)
        expected = LogisticRegression(C=0.01).fit(z, y).predict_proba(z)
        np.testing.assert_allclose(softmax(x @ w.T + b, axis=1), expected)


if __name__ == "__main__":
    unittest.main()

