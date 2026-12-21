# Replaying recorded English swipes

The normal Swift benchmark generates synthetic gestures. Its optional `--replay`
mode instead reads normalized QWERTY paths and writes one rank per line. A zero
means the target was absent from the first three choices. The other runners
use the same format. They run on the Mac, separate from the app.

## Prepare the data

From the repository root, use a fresh temporary directory. Git, Python 3,
Xcode and Rust with Cargo are required. Review the pinned dependencies before
building. Neither the external model nor any traces need to be committed.

```sh
D="$PWD/ios/Tests/SwipeBenchmark"
T=$(mktemp -d)
git clone https://github.com/oneshinyboi/super-swipe-type.git "$T/neural"
git -C "$T/neural" checkout --detach 5ac7dc599225945071e78a2e90dc17618b6eab03
N="$T/neural/crates/super-swipe-type"
tar -xOf "$N/testing/test.jsonl.tar.xz" test.jsonl | python3 "$D/sample.py" > "$T/real"
wc -l "$T/real"
```

The script samples 1,000 traces with a fixed seed using reservoir sampling.
It skips flagged sentences, targets outside a–z, single letters and paths
shorter than two samples. It keeps out-of-vocabulary words. Rows contain
the target, preceding word (or a dash), then triples of normalized x, y and
elapsed milliseconds. The sample comes from the neural engine's own test
file. It cannot tell us how accurately any engine will decode a particular
person's swipes on a half-folded phone.

## Compare engines

```sh
swiftc -O ios/Duo/SwipeMatcher.swift "$D/main.swift" -o "$T/base"
"$T/base" --replay < "$T/real" > "$T/laptop"

git clone https://github.com/libswipetype/libswipetype.git "$T/lib"
git -C "$T/lib" checkout --detach b4d2f26319b3aba6f184c9a9fae0af8d2dcbeeae
C="$T/lib/swipetype-core"
awk '/^[a-z]+$/ && length>1 {printf "%s\t%d\n",$1,1000000/NR}' ios/Duo/English.txt > "$T/en.tsv"
python3 "$T/lib/scripts/gen_dict.py" "$T/en.tsv" "$T/en.glide" --lang en-US
clang++ -std=c++17 -O3 -I"$C/include" "$C"/src/*.cpp "$D/LibSwipeType.cpp" -o "$T/glide"
"$T/glide" "$T/en.glide" < "$T/real" > "$T/libswipetype" 2>"$T/diagnostics"

mkdir -p "$N/src/bin"
cp "$D/replay.rs" "$N/src/bin/"
(cd "$N" && RTEN_NUM_THREADS=1 cargo run --release --locked --bin replay < "$T/real" > "$T/super")
for name in laptop libswipetype super; do
    awk -v label="$name" '{first+=($1==1); top+=($1>=1 && $1<=3)} END {print label,first,top,NR}' "$T/$name"
done
```

The columns are engine, first-choice hits, top-three hits and total gestures.
Laptop and libswipetype use the compact benchmark geometry and Laptop's
English word list. The C++ adapter uses inverse rank to approximate frequency
and relaxes the length filter because a swipe can cross many unrelated keys.
Super Swipe Type uses its bundled English model, vocabulary and normalized
keyboard. Laptop and Super Swipe Type receive the actual previous word.
The C++ engine accepts only the gesture. These are end-to-end decoder tests,
including vocabulary coverage and context, with no personal correction history.

## Sentence context evaluation

With the same pinned data and variables above, run the Swift matcher on a
separate sample. This draw excludes the original 1,000 paths and reserves
the first 2,500 remaining traces for development. The final 5,000 include
up to eight preceding words in the second column, separated by commas.
The replay supplies the correct prefix from the dataset, so earlier typing
errors do not propagate. Results vary with the English embeddings on the OS.

```sh
tar -xOf "$N/testing/test.jsonl.tar.xz" test.jsonl | python3 "$D/sample.py" --holdout "$T/real" > "$T/held"
"$T/base" --replay < "$T/held" | awk '{first+=($1==1); top+=($1>0)} END {print first,top,NR}'
```

| Matcher on macOS | First choice | Top three |
| --- | ---: | ---: |
| Original dictionary and matcher | 4103 | 4389 |
| Expanded dictionary alone | 4242 | 4568 |
| Expanded dictionary and ordered key scoring | 4306 | 4575 |
| All changes including sentence context | 4312 | 4576 |
