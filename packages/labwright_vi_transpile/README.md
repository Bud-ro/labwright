# labwright_vi_transpile

Transpiles block diagrams from LabVIEW VIs into Dart code. Generated code from a block diagram can serve as a significantly compact option for extracting logic. Of course this will NOT provide idiomatic Dart code and will often be very weird. However it will be idiomatic code that tries its best to be functionally equivalent. Also as usual, be warned that this package should really not be relied upon at the moment.

Given the goal of functional equivalency, **Output is all-or-nothing**. `LvRefusal` is thrown for block diagrams we can't yet fully understand, or can understand but don't have a function for in `labwright_lv_runtime`.

[TODO]: We could probably get rid of this limitation? And make the operations not re-normalize all the time.

The code generated assumes `int` is an i64 as it is on any platform other than web. On the web `int` is a double, so the behavior is incorrect.

(The rest of the README is Claude-slop but it's decently informative so I've left it in)
---

## Type mapping

| LabVIEW | Dart |
| --- | --- |
| U8, U16, U32, I8, I16, I32 | `int`, renormalized to its width after every arithmetic operation |
| I64 | `int` |
| U64 | `int` holding the raw bits (see below) |
| SGL | `double`, narrowed to binary32 |
| DBL | `double` |
| Boolean | `bool` |
| String | `String` whose code units are the bytes (Latin-1) |
| Path | `LvPath` |
| Refnum | `LvRefnum` (opaque) |
| Variant | `LvVariant` (opaque) |
| Timestamp | `LvTimestamp` |
| 1-D array | `dart:typed_data` list for numeric elements (`Uint8List`, …), `List<T>` otherwise |
| 2-D and 3-D array | `LvArrayNd`: a flat, row-major typed list plus dimension lengths |
| Named cluster, typedef'd cluster | class with `final` fields and a `const` named-parameter constructor |
| Anonymous cluster | record, with named fields when every member has a usable name |
| Enum | `enum` (an item's value is its `index`) |
| Error cluster | `LvError` |
| Class object | class holding the LabVIEW class's private data; inheritance is not modelled |

Things to know:

- **U64** arithmetic and bitwise operators work as-is, but comparison, division, `>>` and `toString` read the value as signed. `LvArithmeticHazard` lists each wrong operator and its correct form.
- **Strings are bytes.** Read them back with `latin1.encode(s)`, never `utf8.encode(s)`. Whether the bytes are UTF-8 text is the caller's decision.
- **Type identity is structural.** Two clusters share a class only when their member names and types agree. A different shape wanting a name already taken gets a numeric suffix.
- **Arrays grow in a `List` builder** and are converted to their typed storage once, where the value leaves the node or loop that built it.

**Not mapped** (any VI using one is refused): extended-precision and complex floats, fixed-point, unit-carrying floats, waveform and digital data, pictures, tags, and the subString and subArray types. Fixed-size arrays are treated as dynamically sized.

## Error handling

Error clusters are carried in one of two modes:

- **`exceptions`** (default): `error in` and `error out` leave the function signature. The function throws if its error status is set on exit, and a subVI call that fails throws instead of returning an error.
- **`threaded`** (opt-in): error terminals stay ordinary `LvError` parameters and results, and nothing throws. LabVIEW's per-node skip-on-error behaviour is not reproduced.

## What lowers

**Structures**

- For and While loops, including shift registers and auto-indexing and conditional tunnels
- Case structures over a boolean or error-cluster selector with two frames
- Flat Sequence and Diagram Disable
- In Place Element with array index/replace or cluster unbundle/bundle pairs

Refused: Case structures with any other selector or more than two frames, a shift register that is read without an initial value, an auto-indexing input tunnel on a While loop, and In Place Element over a data value reference.

**Primitives**

The supported set is deliberately narrow. A node lowers only when both what it is and which terminal plays which role are known.

- Commutative arithmetic and logic, unary operations, and width conversions
- Index Array and Replace Array Subset (1-D), Search 1D Array
- Bundle and Unbundle By Name
- String Subset, Match Pattern, To Lower Case, Format Into String (constant format string; `s`, `d`, `x`, `X`, `f` conversions)
- Build Path, Type Cast, Random Number (0-1)
- Compound Arithmetic in two of its five modes

**Subtract, Divide and the ordered comparisons are not supported**, because nothing decoded says which terminal is the left operand. Sort 1D Array, Boolean To (0,1), the number/boolean-array conversions and Transpose 2D Array are also refused.

Where an operation's behaviour outside its normal domain is unknown (a String Subset past the end of the string, a negative Initialize Array size), the code lowers and the runtime throws at that boundary instead of inventing a value. Integer conversions of out-of-range values are marked `TODO(lv-convert-range)`: whether LabVIEW truncates or saturates is not established.

**SubVI calls**

A call lowers to a Dart call with named arguments, and each callee is emitted once into the same file. The callee is found through the caller's own link entry, falling back to a file-name lookup. A call is refused when the callee is missing, has no connector pane, or is ambiguous.

Five `<vilib>` VIs are implemented in the runtime: `Space Constant`, `Application Directory`, `Trim Whitespace`, `Color to RGB` and `Error Cluster From Error Code`.
