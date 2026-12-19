# Labwright

Labwright is an open, cross-platform, Dart-based framework intended for writing End to End (E2E) tests with hardware in the loop (HIL). The design is similar to that of the `integration_test` package, but with additional concerns such as tracing E2E tests back to requirements, DAQ awareness, sharding of tests, refined data capturing and test reports, etc.

To aid in this goal, the project also aims to parse and extend common formats used in a lab and testing environment. The main ones being National Instruments' (NI) TestStand™ `.seq` sequence format, and--consequently due to the tie in--the LabVIEW™ `.vi` format. The main benefit to doing this is allowing for the partial or even complete export of TestStand™ sequence logic to an equivalent Labwright framework code representation (or perhaps the other way around!).

Emulation / re-implementation of the LabVIEW™ or TestStand™ runtimes is out of scope. The primary goal with parsing is to generate (highly readable, and sometimes functional!) code which can then be used as a basis for re-implementation (with or without the Labwright testing API). Switching between vastly different programming models requires intentional refactoring to make things idiomatic.

## Development

Requires Dart 3.11 and Zig 0.17.1. Dart `packages` share one native [pub workspace](pubspec.yaml).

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

To support all of this the `native` folder contains parsing code written in Zig to make the core super fast and well-modeled. Additionally a C API is provided, and generated from the Zig implementation.

## Why Dart

There are many reasons:
- Dart is a mature language and Google has done an EXCELLENT job at making every part of the language well-thought out and cohesive. JavaScript/TypeScript projects with dozens of hours of care put into the lint rules, static analyzers, formatters, etc. can't even SCRATCH what Dart simply does out of the box.
  - These design decisions make it a [Pit of Success](https://blog.codinghorror.com/falling-into-the-pit-of-success/) language
- C interop is mature and feels nice
- Dart is fairly fast, certainly fast enough for testing things from a user perspective
- Dart is very "safe" and has good a `async` story
- Dart code is very compact and expressive, which goes a LONG way when writing code and tests you want to maintain for a long time
- Dart code is very "library" oriented. Your app is the consumer of its own library. This makes it easy to design for modularity and for others to depend on your logic later.
- Dependency culture is MUCH better on `pub.dev` than on `npm`. You end up with fewer transitive dependencies.

## Legal

All files unless otherwise noted are provided under the BSD three clause license. See [LICENSE](LICENSE).

TestStand™ and LabVIEW™ are trademarks of National Instruments. Neither Labwright, nor any
software programs or other goods or services offered by Labwright, are affiliated with,
endorsed by, or sponsored by National Instruments. References to these products throughout
this project are nominative — used only to identify the file formats and tools that Labwright
reads and interoperates with. No package, app, or logo in this repository is named after an
NI trademark. See NI's [trademark and logo guidelines](https://www.ni.com/en/about-ni/legal/trademarks-and-logo-guidelines.html).
