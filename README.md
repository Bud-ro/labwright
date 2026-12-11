# Labwright

Labwright is an open, cross-platform, Dart-based framework intended for writing End to End (E2E) tests with hardware in the loop (HIL). The design is similar to that of the `integration_test` package, but with additional concerns such as tracing E2E tests back to requirements, DAQ awareness, sharding of tests, refined data capturing and test reports, etc.

To aid in this goal, the project also aims to parse and extend common formats used in a lab and testing environment. The main ones being National Instruments' (NI) TestStand™ `.seq` sequence format, and--consequently due to the tie in--the LabVIEW™ `.vi` format. The main benefit to doing this is allowing for the partial or even complete export of TestStand™ sequence logic to an equivalent Labwright framework code representation (or perhaps the other way around!).

Emulation / re-implementation of the LabVIEW™ or TestStand™ runtimes is out of scope. The primary goal with parsing is to generate (highly readable, and sometimes functional!) code which can then be used as a basis for re-implementation (with or without the Labwright testing API). Switching between vastly different programming models requires intentional refactoring to make things idiomatic.

## Development

Requires Dart 3.11, Zig 0.17.1, and gnat_native 16.1.0. Dart `packages` share one native [pub workspace](pubspec.yaml).

```sh
dart pub get
dart analyze
dart run tool/fetch_corpus.dart # Fetch data for corpus tests
dart test packages # Run all tests
```

## Projects

Detailed READMEs can be found in the relevant folders.

| Dart Package/App         | Description                                                                                                         |
|--------------------------|---------------------------------------------------------------------------------------------------------------------|
| `labwright`              | The Labwright E2E testing API                                                                                       |
| `labwright_lv_runtime`   | Stubs for `.vi` format runtime code. Aids in lowering `.vi` to "real" Dart code but shouldn't be consumed directly. |
| `labwright_project`      | Library for understanding XML-based project files (`.lvproj, .lvlib, .lvclass, .xctl, .xnode`).                     |
| `labwright_rsrc`         | Dart bindings to native RSRC parser. This is the format used in `.vi` and other files.                              |
| `labwright_seq`          | Dart parser for `.seq` format.                                                                                      |
| `labwright_tdms`         | Util lib for TDMS file format                                                                                       |
| `labwright_vi_transpile` | Lib used to transform parsed `.vi` info into functional Labwright API code.                                         |
| `labwright_vi_inspector` | Near pixel-perfect rendering of `.vi`'s                                                                             |

To support all of this, there are also `native` projects to make the core fast. SPARK and Zig are used to parse the format. In particular SPARK also has attached proofs to assert "nice" properties about our parsers.

## Why Dart

Hardware does things in the real world. Most things in the real world are (relative to computers) VERY slow. So developer tooling, a strong framework for developing UIs, and the ability to write async code and other constructs that make tests _very_ compact all outweigh speed. Dart has AoT compilation so speed also is generally acceptable.

Dart also just does things right. Think pit of success as opposed to pit of despair (JavaScript ahem). In terms of things that Dart does specifically:
- Dart pushes you to break code into packages, and make those library oriented (so you use your own library). Sharing code in an org is often easier to do due to this.
- Dart analyzer is amazing. The default lints are helpful, and you can opt into stronger and stronger subsets of the language by using more built-in lints. At the limit you can write an [analyzer plugin](https://dart.dev/tools/analyzer-plugins) to add custom diagnostics. As Labwright grows there will inevitably be edge cases or discovered abuses of the API that can't be written away (maybe not even with a breaking change) which we can protect against with a lint rule.
- The type system is not bolted on like TypeScript's or Python's
- Dependency culture is MUCH better on `pub.dev` than on `npm`. People actually know how to use `semver` and `dart` does NOT allow duplicate versions in your project like `npm` does. That means you actually are forced to think about dependencies and will generally have a lockfile that's an order of magnitude (or more) shorter than you do in JS.

## Legal

All files unless otherwise noted are provided under the BSD three clause license. See [LICENSE](LICENSE).

TestStand™ and LabVIEW™ are trademarks of National Instruments. Neither Labwright, nor any
software programs or other goods or services offered by Labwright, are affiliated with,
endorsed by, or sponsored by National Instruments. References to these products throughout
this project are nominative — used only to identify the file formats and tools that Labwright
reads and interoperates with. No package, app, or logo in this repository is named after an
NI trademark. See NI's [trademark and logo guidelines](https://www.ni.com/en/about-ni/legal/trademarks-and-logo-guidelines.html).
