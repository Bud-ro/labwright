# labwright_rsrc

Labwright RSRC is a Zig library which provides understanding of [LabVIEW™ resource container files](https://labviewwiki.org/wiki/Resource_Container) (VIs, controls, libraries, menus, PNG snippets that embed a VI, etc.). This parsing is provided for virtually every version beyond 8.0 (it's hard to find any files out there from before version 8.0!).

## Design and Features

[TODO]: I _really_ need to be confident in the "table" concept before merging. It's not immediately clear to me still how these work, nor if "derived table" even makes sense. Why isn't that just the normal table for that? Also are we not "building our model" for the block diagram across the entire corpus? Seems like a huge mistake if so.

[TODO]: Name the Zig types that link out to these concepts. It would help a ton if people could attach this informal description to function names and types!

The library design operates on the concept of a "table". When the library parses a file, it produces a set of tables, generally one table per resource block. Under the hood, tables are an array of fixed-size "rows" which just point into a shared pool of bytes (the contents of the `.vi` generally). 

This design is _very_ friendly for making an API that can be called from literally any language. Additionally it's quite conducive to code-gen, meaning a binding (and idiomatic API) can be generated in any language that can call C. Best of all it's quite cheap, since "parsing" is pretty much just a bunch of slicing.

The normal tables tell you what's _in_ a file. There are also "derived" tables that tell you what it _means_. Generally this is not needed, but block diagrams, front panels, etc. are stored as a flat stream of items and it's quite hard to understand what it all means. A derived table can actually reveal the structure it takes on, including the nodes on the diagram, their terminals, the wires between them, the controls on the front panel, etc.

[TODO]: Derived tables are lazy computed the first time you ask for one. I'd imagine this is not desired behavior.

(There's also "catalog tables") [TODO] Again do we even want this? "The catalog holds what the library itself knows about the format: the section tags, the heap record classes and attributes, the primitive function ids and their names." Why isn't this just something that's well covered?

## Clean Room
This package is "clean-room" to the best extent possible. This means:
- I (the author) have NEVER downloaded LabVIEW™, TestStand™, or any other program that would require agreeing to a "no reverse engineering" clause in a EULA
- Having not downloaded it from anywhere, there's no information in this repo from any decompilations of the original software.
- All information derived about LabVIEW has come from online info such as screenshots, VI snippets, manuals (that aren't login gated), and a large corpus of the file formats of interest (`.vi`, etc.)

## Testing
A great number of files are used to test this software. You can see them at https://github.com/Bud-ro/vi-snippets and https://github.com/Bud-ro/vi-corpus (feel free to contribute more!). These files are all hosted in a master corpus repo in accordance with the provided LICENSEs. Those files allow for some simple but powerful tests:
- All files must parse without crashing.
- Parsed files must emit byte-exact data. This ensures we actually have well-built models that represent the data well.
- All files must meet "laws" of the format (e.g. "if field X is present then Y is absent")

## C API
There's a C API available so you can bind into this library from any language you desire. The `include/labwright_rsrc.h` header is there for that, as well as `description/labwright_rsrc.json` which can aid in generating a bindings lib. Take a look at the [Dart bindings](../../packages/labwright_rsrc/README.md) to see an example of how to build a high quality, idiomatic interface with this metadata.

## Want to Contribute?
I'd ask that you contribute in one of two ways:
- Send me example `.vi`'s and snippets that mis-parse, don't render correctly, or don't transpile correctly. High quality examples are not only useful for labwright but any other project that wants to take a similar approach.
- Make an issue on GitHub. Save PRs for extremely trivial fixes.

## Legal

All files unless otherwise noted are provided under the BSD three clause license. See [LICENSE](../../LICENSE).

TestStand™ and LabVIEW™ are trademarks of National Instruments. Neither Labwright, nor any
software programs or other goods or services offered by Labwright, are affiliated with,
endorsed by, or sponsored by National Instruments. References to these products throughout
this project are nominative — used only to identify the file formats and tools that Labwright
reads and interoperates with. No package, app, or logo in this repository is named after an
NI trademark. See NI's [trademark and logo guidelines](https://www.ni.com/en/about-ni/legal/trademarks-and-logo-guidelines.html).
