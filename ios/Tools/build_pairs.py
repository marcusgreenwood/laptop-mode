"""Run with the SymSpell bigram file listed in Duo/JBoard-Notices.txt."""

import collections
import hashlib
import math
import pathlib
import sys

resources = pathlib.Path(__file__).resolve().parents[1] / "Duo"
source = pathlib.Path(sys.argv[1]).read_bytes()
if hashlib.sha256(source).hexdigest() != "fd892a160184101dd7ae807ac5a302d01fcea1c47304181a8ed7ed9c94545bcd":
    raise ValueError("Expected the pinned SymSpell dictionary in JBoard-Notices.txt")

allowed = set((resources / "English.txt").read_text().splitlines()) | {"a", "i"}
pairs = collections.defaultdict(dict)
total = collections.Counter()
for line in source.decode("utf-8-sig").splitlines():
    first, second, count = line.split()
    if first in allowed and second in allowed:
        pairs[first][second] = int(count)
        total[second] += int(count)


def weight(word, count, peak):
    # Reward likely continuations and discount words that follow almost anything.
    # Store hundredths of a key pitch, capped to keep close matches competitive.
    score = 22 + 5 * math.log(count / peak) + 2.1 * math.log(total["the"] / total[word])
    return round(max(1, min(32, score)))


with (resources / "english-next-words.txt").open("w", encoding="utf-8") as output:
    for first, group in sorted(pairs.items()):
        peak = max(group.values())
        ranked = sorted(group, key=group.get, reverse=True)
        entries = [f"{word}:{weight(word, group[word], peak)}" for word in ranked]
        print(first, *entries, sep="\t", file=output)
