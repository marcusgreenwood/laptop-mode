"""Read the upstream test.jsonl on stdin. Emit no session IDs or absolute timestamps."""
import argparse
import json
import random
import re
import sys

parser = argparse.ArgumentParser()
parser.add_argument("--holdout", help="Exclude the existing 1,000-trace replay and emit 5,000 with context")
args = parser.parse_args()
rng = random.Random(18201 if args.holdout else 473)
limit = 9000 if args.holdout else 1000
sample = []
count = 0
for line in sys.stdin:
    row = json.loads(line)
    word = row["word"].lower()
    points = row["data"]
    if row.get("potentially_invalid_sentence") or not re.fullmatch("[a-z]{2,}", word) or len(points) < 2:
        continue
    count += 1
    slot = count - 1 if count <= limit else rng.randrange(count)
    if slot >= limit:
        continue
    sentence = row["sentence"].lower().split()
    index = row["word_idx"]
    previous = sentence[index - 1].strip(".,!?;:") if 0 < index <= len(sentence) else ""
    if args.holdout:
        words = [s.strip(".,!?;:") for s in sentence[max(0, index-8):index]]
        if words and words[-1] == previous and previous:
            previous = ",".join(w for w in words if w)
    start = min(p["t"] for p in points)
    trace = " ".join(f'{p["x"]} {p["y"]} {p["t"] - start}' for p in points)
    record = f'{word} {previous or "-"} {trace}'
    if slot == len(sample):
        sample.append(record)
    else:
        sample[slot] = record
if args.holdout:
    # Compare the paths rather than the context column, which now includes earlier words.
    with open(args.holdout) as source:
        excluded = {line.rstrip().split(" ", 2)[2] for line in source}
    sample = [row for row in sample if row.split(" ", 2)[2] not in excluded]
    if len(sample) < 7500:
        raise ValueError("Insufficient gestures for separate development and test sets")
    sample = sample[-5000:]
for row in sample:
    print(row)
