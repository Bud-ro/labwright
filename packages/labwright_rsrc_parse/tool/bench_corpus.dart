import 'dart:io';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';

import '../../../tool/corpus.dart';
import 'corpus_vis.dart';

void main(List<String> args) {
  final passes = args.isEmpty ? 1 : int.parse(args.first);
  final files = listCorpusVis(corpusVi);
  final loaded = [for (final file in files) readCorpusVi(file)];
  final totalBytes = loaded.fold<int>(0, (sum, bytes) => sum + bytes.length);
  var models = 0, failures = 0, objects = 0;
  final watch = Stopwatch()..start();
  for (var pass = 0; pass < passes; pass++) {
    for (final bytes in loaded) {
      try {
        final model = buildViModel(bytes);
        models++;
        for (final heap in model.heaps) {
          objects += heap.objects.length;
        }
        model.dispose();
      } catch (_) {
        failures++;
      }
    }
  }
  watch.stop();
  final seconds = watch.elapsedMicroseconds / 1e6;
  stdout.writeln(
    'files=${loaded.length} passes=$passes bytes=$totalBytes models=$models failures=$failures '
    'objects=$objects seconds=${seconds.toStringAsFixed(3)} '
    'mb_per_s=${(totalBytes * passes / 1e6 / seconds).toStringAsFixed(1)} '
    'max_rss_mb=${(ProcessInfo.maxRss / 1e6).toStringAsFixed(0)}',
  );
}
