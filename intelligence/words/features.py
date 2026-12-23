"""What the model sees of a line: the letters of its words, hashed. The same
arithmetic as lib/services/words/word_model.dart, exact in a browser too (no
product reaches 2^53).

A text becomes " milk chocolate " with every space 0 and letters 1..26. Its
features are every run of 3, 4 and 5 letters inside a word and its edges, and
every whole word; in a text of several words the first and the last word give
theirs a second time, marked, because which word comes first or last says what
the thing is ("tomato soup", "soupe de tomates"). And the text as a whole.
"""
import numpy as np

from things import fold

MAX = 50
M = 0x3FFFFFFF


def codes(texts, folded=False):
    out = np.zeros((len(texts), MAX), np.int64)
    n = np.zeros(len(texts), np.int64)
    for i, t in enumerate(texts):
        f = (" " + (t if folded else fold(t)) + " ")[:MAX]
        out[i, :len(f)] = np.frombuffer(f.encode(), np.uint8)
        n[i] = len(f)
    out = np.where(out >= 97, out - 96, 0)
    return out, n


def mix(h, buckets):
    h = h ^ (h >> 15)
    h = (h * 0x2F5B) & M
    h = h ^ (h >> 13)
    return h & (buckets - 1)


def features(texts, buckets, folded=False):
    """(row, bucket) pairs."""
    c, n = codes(texts, folded)
    r, w = c.shape
    pos = np.arange(w)[None]
    inside = pos < n[:, None]
    space = (c == 0) & inside
    words = space.sum(1) - 1  # a text always has its two edges
    word = np.cumsum(space, 1) - 1  # the word a letter is in, the space before it included
    many = words > 1
    rows, idx = [], []

    def emit(mask, h, salt, at_word):
        y, x = np.nonzero(mask)
        v = h[y, x]
        rows.append(y)
        idx.append(mix(v ^ (salt * 7919), buckets))
        for role, sel in ((1, 0), (2, words - 1)):
            m = many[y] & (at_word[y, x] == (sel if np.isscalar(sel) else sel[y]))
            rows.append(y[m])
            idx.append(mix(v[m] ^ ((salt + role * 16) * 7919), buckets))

    for size in (3, 4, 5):
        h = np.zeros((r, w - size + 1), np.int64)
        for k in range(size):
            h = (h * 31 + c[:, k:w - size + 1 + k]) & M
        ok = np.arange(w - size + 1)[None] + size <= n[:, None]
        for k in range(1, size - 1):
            ok = ok & (c[:, k:w - size + 1 + k] != 0)
        emit(ok, h, size, word[:, :w - size + 1])
    # Whole words: rolled from the space before to the letter before the next.
    h = np.zeros(r, np.int64)
    ends = np.zeros((r, w), np.int64)
    for x in range(w):
        h = np.where(c[:, x] == 0, 0, (h * 31 + c[:, x]) & M)
        ends[:, x] = h
    last = np.zeros((r, w), bool)
    last[:, :-1] = (c[:, :-1] != 0) & (c[:, 1:] == 0) & inside[:, 1:]
    emit(last, ends, 9, word)
    # The text as a whole.
    h = np.zeros(r, np.int64)
    for x in range(w):
        h = np.where(inside[:, x], (h * 31 + c[:, x] + 1) & M, h)
    y = np.nonzero(many)[0]
    rows.append(y)
    idx.append(mix(h[y] ^ (12 * 7919), buckets))
    rows, idx = np.concatenate(rows), np.concatenate(idx)
    o = np.argsort(rows, kind="stable")
    return rows[o], idx[o]
