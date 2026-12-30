# Where the functional proofs stop

Start with the [checked properties](verification.md#what-omega-checks).
These examples explain why the SHA-2 implementation uses direct byte
observations, fixed output positions and a separate executable model.
The library and CI use [Omega 2e2c0831adb](https://github.com/CathedralOS/Omega/tree/2e2c0831adb946a55361b0a04dad3be08c015820).
Recheck the examples when evaluating a newer compiler.

## Observing a byte

The core [little-endian load](https://github.com/CathedralOS/Omega/blob/2e2c0831adb946a55361b0a04dad3be08c015820/source/library/core/collections/byte_observation.omg)
requires space for eight bytes. Its declaration supplies no postcondition
relating the returned bits to indexed input bytes. The following goal
produced an incomplete proof diagnostic (code 36) on the pinned compiler.

```omega
use {omega}/language/core/collections/byte_observation.omg as bytes;

machine read(source: @[u8; 8]) -> u64
    ensures (result & 255) == (source[0] as u64)
{
    |bytes|::load_u64_le(@source[..], 0)
}
```

To repeat, add the import and machine to a service-free consumer, call
`read` with an eight-byte array and run `omega --check --verify` on the
consumer plan. A direct `u8` read with `ensures result == source[0]`
checks successfully. Both SHA-2 word parsers now take individual bytes.
Their contracts state the big-endian sum in mathematical integers.
For SHA-256, [`load_word`](../native/hash/sha2/compress32.omg) also
connects that sum to the indexed source bytes and the cell just written.
The load loop tracks an arbitrary initial index. Before each write,
the chosen slot is either outside the prefix or already represents the
corresponding four bytes. Each write extends this prefix by one. At
position 16 the chosen slot must be inside it.
The [MAC comparison](../native/mac/comparison.omg) also uses individual
bytes and specifies equality over the original arrays.

[Omega #30415](https://github.com/CathedralOS/Omega/pull/30415) fixed a
separate lowering error for computed const arguments such as
`cell::<Offset + 2>(bytes, result)` in mathematical definitions. It
preserves the requirement that the argument be a closed integer.
The comparison predicates here use an ordinary mathematical offset, so
their proofs also work on the pinned version.

## Remembering writes across a loop

In [the earlier SHA-256 encoder](https://github.com/CathedralOS/Cryptography/blob/b22bb53b1885972f1139c29bc5b5363ef0e0dcb0266f500641724057637ed532/native/hash/sha256.omg),
`encode` and its nested `word` advanced an index after writing four bytes.
To reproduce the first-byte obligation, add the following two clauses
after the index requirement in **both** machines and check
`tests/native/build.omg`.

```omega
ensures word_index > 0 || destination[0] == (((chaining_words[0] >> 24) & 255) as u8)
ensures word_index == 0 || destination[0] == old(destination[0])
```

The checker could not establish that later iterations preserve the
first byte. The [32-bit](../native/hash/sha2/encode32.omg) and
[64-bit](../native/hash/sha2/encode64.omg) encoders have fixed-size
outputs, so each helper now returns an array with every position checked.
Enumerating all possible block positions for a variable-length
message would be impractical.

## Checking the finished schedule

In [the expansion loop](../native/hash/sha2/compress32.omg), `expand_word`
checks the stored word against the incoming words at offsets 2, 7, 15
and 16. Both recursive heads require the erased index `preserved` to
precede the next write. Both guarantee that the selected word equals
its value on entry. This also covers the base case at position 64.
Adding `schedule[position - 1] = scheduled;` after the intended store
prevented verification of the preservation clause.

`prepare_schedule` tracks two independently chosen indices. The initial
index passes through loading and expansion, so its final word represents
the four original bytes. A second index selects any expanded word.
Four erased arguments name its sources and `sources` fixes their exact
offsets. As soon as a write brings that word into the prefix, the loop
must establish the recurrence and keep it true through position 64.
The final equation reads all five cells from the completed array.

The compression call selects words 0 and 16. Using this result in every
round still requires instantiating the facts at the index that round
reads. To exercise the recurrence check independently of the executable
store, change the middle source offset in `sources` from 7 to 6 and
pass 10 instead of 9 at the compression call. The `expand_word`
postcondition then fails to verify with incomplete code 36.

## Checking the round constants

At the call to `begin_rounds`, the checker sees the actual constant
array. The [specification](../native/hash/sha2/constants32.omg) lists
the first 64 primes in order and the integer part of each cube root.
Let `scale = 2^32` and `root = whole * scale + word`. For each slot,
the checker proves both inequalities in mathematical integers.

```text
root³ ≤ prime × scale³ < (root + 1)³
```

These bounds determine the integer part and the 32 fractional bits
without rounding. The proof takes the prime list as input. Primality
and completeness of that list are outside its scope.
Changing the final word from `0xc67178f2` to `0xc67178f3` failed the
requirement for rounds 56 through 63 at the call from `compress`.

## Transferring the working words

The [SHA-256 loop](../native/hash/sha2/compress32.omg) checks its two
entry cases separately. At position zero the working words equal the
incoming state. On each recursive call the previous position, eight
operands, selected constant and schedule word travel as erased arguments.
The caller must establish that the two selected words match the arrays
at the preceding index, advance the position by one and establish all
eight equations. The last round passes its result directly to
`finish`, which requires position 63 and checks all eight additions.

This checks the transfers in the loop for the arrays supplied to it.
The compression interface still needs a single postcondition relating
its output to the original block and chaining words. A complete SHA-256
proof must connect each round to the schedule equation for its index and
preserve the chaining words and pending suffix across every update.
The padding case must relate the final one or two blocks to the original
message. The [reference consumer](../tests/reference/main.omg) compares
these observable stream states and the final output on a finite corpus.
Its independent [whole-message calculation](../tests/reference/sha256.omg)
is executable test evidence. HMAC and HKDF inherit this boundary.

## Padding bytes

The [padding helpers](../native/hash/sha2/padding32.omg) accept erased
indices so callers can select a byte without adding a runtime read.
`begin` guarantees the marker at the pending count. Any selected
byte before it retains its original value, and any selected byte after
it is zero. Starting `clear_prefix` at zero establishes a zero at any
selected position below 56. The [length writer](../native/hash/sha256.omg)
preserves three selected positions below 56 while writing the length.

With fewer than 56 pending bytes, `single_block` carries the three
observations through the length write. Its caller selects byte 0,
the marker and byte 55. For 56 through 63 pending bytes, the caller
selects bytes 0 and 63 in the first block and byte 0 in `second_block`.
Both final block contracts include all eight big-endian bytes of the
original byte count multiplied by eight.

In isolated checks, changing the marker to 0x81 or stopping either
clearing loop one byte early failed verification. Passing a zero count
to the length writer blocked both final block proofs with incomplete
code 36. The proof still needs to relate the pending bytes on entry to
the original message and carry the block guarantees into compression.

## Native placement of a borrowed view

In the reference consumer, `splits` advances the cut position.
`one_split` owns a fresh linear stream and `check_prefix` borrows it.
When the recursive machine itself owned the stream and formed a slice
directly from its tail, checking could succeed while the native build
refused the view with `UnsupportedOperationInScalarFunction`. The same
shape reproduced with a linear record containing a fixed byte array and
a counter, without a hash. Keeping the shared view in the borrowed
helper works on both supported targets. The
[native view rules](https://github.com/CathedralOS/Omega/blob/2e2c0831adb946a55361b0a04dad3be08c015820/wiki/spec/terminal-psi/byte_views.md#work-and-native-realization)
require a compiler to reject placements it cannot realize. Recheck
native builds as well as contracts when moving these calls.
