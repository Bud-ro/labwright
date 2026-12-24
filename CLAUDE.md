# Agent Instructions
No updates to CLAUDE.md or any README.md's (except for code examples). Feel free to suggest updates to these files so the maintainer can edit them.

Heavy emphasis is placed upon clean-room implementation. At no point should you install any NI software. You should always follow NI's legal guidelines: https://www.ni.com/en/about-ni/legal.html the most pressing being those around trademark: https://www.ni.com/en/about-ni/legal/trademarks-and-logo-guidelines.html

Using resources found on the web is fair game. Screenshots of these programs, GitHub and other repositories with real example files paired with useful context, wikis and blogs, etc. may all be used. We are NOT users of NI's software, so it is fair game to liberate the format.

## Current Focus

Total understanding of every single byte, and support for every version of every file format. The RSRC reader and TestStand readers are most pressing here.

## Conventions

- **Merging:** No merges into develop
- **Privacy:** NEVER put the maintainer's real name in source, comments, commit messages, or docs.
- **Performance:** Optimize for high performance, small memory footprint, and fast feedback loops. The faster our feedback loop the more we can build. This includes total test time, CI time, analysis time, proof time, etc.
- **No Hacks:** It is easy and fast to write a corpus test. Do so in order to claim anything as true for the format.
- **Use Documentation:** When semantics of LabVIEW or TestStand are unknown, you can refer to one of the user manuals (in `.claude/manuals`, ask a user to download them if not there).
- **Commits:** commit ONLY your own files, by **explicit path**. Never `git add -A`/`-u`. Put `git commit` on its own line.
- **PR descriptions:** Write with knowledge gaps in mind (the reader has no knowledge of the chat), and make them brief. A short description someone reads is better than one that nobody cares to read. You can use GitHub summary blocks to put measurements/timings/etc. in an accessible but collapsed place. The same rule applies to doc comments and other kinds of comments: they describe the code as it is, never the session, review, or brief that produced it.
- **Comments:** Generally do not write comments unless explicitly asked (or unless needed to suppress lint/formatting that can otherwise not be worked around). It is better to have enums, function, variables, etc. properly named (and organized) such that someone can tell what is going on. Doc comments on MAJOR APIs (like enums, and public functions) are an exception. Doc comments 1-4 sentences in length are acceptable for internal files as well.
- **Cleanliness:** Read `script/ci` for the full list of checks that should pass before committing. There's no need to run the script in its entirety since it's slow, but you should at least hit on the easy stuff: `dart analyze`, tests, `./format.sh`, etc. If you add something that should become a check, then create a section in the script with a comment above it.
- **Memory:** Don't use agent memory, and don't use side-channels (tmp files, etc.) for emulating this. Generally memory shouldn't be needed and is better handled by creating TODO lists/goals in the harness.

## Code style

- We're dealing with a great deal of serialized/deserialized data. Ensure that when touching it we use `ByteData` or `Uint8List`. Native code has better tools for this too.
- Magic numbers are DANGEROUS. There are situations where it is okay, but generally you should catalog constants using an enhanced `enum` with strong doc comments.
- American spelling. Color instead of colour.

## Testing

- The corpus ensures that our code works on a generalized set of examples, run `dart run tool/fetch_corpus.dart` to fetch it.
- Run `dart analyze packages` and `dart test packages` for the workspace.
- Run `flutter analyze` and `flutter test` for the apps.
- We have snapshot tests sometimes too.
