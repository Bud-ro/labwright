import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_vi_inspector/src/bd_oracle.dart';
import 'package:labwright_vi_inspector/src/prim_icon_catalog.dart';
import 'package:labwright_vi_inspector/src/prim_icon_choice.dart';
import 'package:labwright_vi_inspector/src/scene_details.dart';

import '../test/util.dart';

/// Writes the per-snippet primitive icon key review list:
///     flutter test tool/write_icon_review_list.dart --dart-define=PRIM_REVIEW_LIST=1
void main() {
  const enabled = String.fromEnvironment('PRIM_REVIEW_LIST');
  testWidgets('write the per-snippet icon review list', (tester) async {
    if (enabled.isEmpty) {
      markTestSkipped('pass --dart-define=PRIM_REVIEW_LIST=1 to generate');
      return;
    }
    final pngs = snippetCorpusPngs();
    final out = StringBuffer(
      '# Icon review run-down\n\n'
      'Per snippet, the primitive icon keys on its diagram (dedup within the\n'
      'snippet). Statuses reflect lib/src/prim_icon_catalog.dart at\n'
      'generation time; regenerate with\n'
      '`flutter test tool/write_icon_review_list.dart --dart-define=PRIM_REVIEW_LIST=1`.\n',
    );
    final keysBySnippet = <String, Set<String>>{};
    await tester.runAsync(() async {
      for (final f in pngs) {
        final table = tablesOfBytes(f.readAsBytesSync());
        if (table == null) continue;
        final keys = <String>{};
        for (final o in table.objects) {
          final key = sceneIconKey(o);
          if (key == null) continue;
          keys.add(primIconName(key));
        }
        if (keys.isNotEmpty) keysBySnippet[f.uri.pathSegments.last] = keys;
      }
    });
    String describe(String key) {
      final op = key.startsWith('prim')
          ? primitiveName(int.parse(key.substring(4)))
          : null;
      final status = kPrimIconStatus[key];
      return '`$key`${op != null ? ' ($op)' : ''}'
          '${status == null
              ? ' — no asset'
              : status == PrimIconStatus.verified || status == PrimIconStatus.verifiedHand
              ? ' ✓'
              : ''}';
    }

    for (final name in keysBySnippet.keys.toList()..sort()) {
      final keys = keysBySnippet[name]!.toList()..sort();
      out.writeln('\n## $name\n');
      for (final key in keys) {
        out.writeln('- ${describe(key)}');
      }
    }
    final appDir = '${repoRoot().path}/apps/labwright_vi_inspector';
    File(
      '$appDir/assets/prim_icons/REVIEW.md',
    ).writeAsStringSync(out.toString());
    // ignore: avoid_print
    print('wrote review list for ${keysBySnippet.length} snippets');
  });
}
