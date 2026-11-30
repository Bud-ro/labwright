import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';

class ViLoad {
  const ViLoad.ok(this.summary) : error = null;
  const ViLoad.failed(this.error) : summary = null;

  final ViSummary? summary;
  final String? error;

  bool get isOk => summary != null;
}

ViLoad summarize(Uint8List bytes) => parseAndSummarize(bytes).load;

({ViLoad load, ViDoc? doc}) parseAndSummarize(Uint8List bytes) {
  try {
    final doc = ViDoc.parse(bytes);
    return (load: ViLoad.ok(summaryOf(doc)), doc: doc);
  } on ViFormatException catch (e) {
    return (
      load: ViLoad.failed('Not a LabVIEW RSRC (.vi/.ctl) file: ${e.message}'),
      doc: null,
    );
  } catch (e) {
    return (load: ViLoad.failed('Could not parse this file: $e'), doc: null);
  }
}
