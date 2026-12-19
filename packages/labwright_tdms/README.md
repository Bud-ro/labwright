# labwright_tdms

NOTE/[TODO]: Do not rely on this package at the moment. It's probably large in scope and any writing functionality should probably just be removed... TDMS is meant for sampled data but here we have all kinds of extra functionality not necessary for the use case. Dart is not a particularly good language for streaming data from, so the writer part should probably just be native.

This package is a pure-Dart reader and non-streaming writer for NI's **TDMS** binary measurement format. `TdmsReader` and `TdmsWriter` are the core types of the package. Additional utilities are
provided for:
- CSV import/export (`csvToTdms` / `tdmsToCsv`). 
- Inspection (`tdms-inspect`)

[TODO]: These should probably be deleted. Either out of scope or wholly inappropriate:
- Structural + Value diffs via `diffTdms`
- JSON structure summary
- `mergeTdms` for combining sharded run archives.

These utilities are exposed as the `tdms2csv`, `tdms-summary`, `csv2tdms`,
`tdms-diff`, and `tdms-merge` CLIs.
