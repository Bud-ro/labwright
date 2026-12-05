@Tags(['corpus'])
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart' show LwClassRole;
import 'package:labwright_vi_inspector/src/bd_color_aliases.dart';
import 'package:labwright_vi_inspector/src/bd_oracle.dart';
import 'package:labwright_vi_inspector/src/diagram_scene.dart';
import 'package:labwright_vi_inspector/src/diagram_view.dart';
import 'package:labwright_vi_inspector/src/prim_icon_choice.dart';

import '../tool/prim_icon_extraction.dart';
import 'util.dart';

/// Opt-in (it writes into lib/):
/// `flutter test test/placement_census_test.dart --dart-define=PRIM_PLACEMENT_CENSUS=1`
void main() {
  const enabled = String.fromEnvironment('PRIM_PLACEMENT_CENSUS');
  testWidgets('census LabVIEW icon placements and write the table', (
    tester,
  ) async {
    if (enabled.isEmpty) {
      markTestSkipped('pass --dart-define=PRIM_PLACEMENT_CENSUS=1 to generate');
      return;
    }
    final pngs = snippetCorpusPngs();
    await loadRealTextFont();
    await tester.runAsync(() async {
      final icons = loadPrimIcons();
      final grey = primIconsGrey;
      final artBytes = <int, Uint8List>{};
      final greyBytes = <int, Uint8List>{};
      for (final e in icons.entries) {
        artBytes[e.key] = e.value.rgba;
      }
      for (final e in grey.entries) {
        greyBytes[e.key] = e.value.rgba;
      }
      final census = <String, Map<(int, int), int>>{};
      final coveredCensus = <String, Map<(int, int), int>>{};
      for (final f in pngs) {
        final bytes = f.readAsBytesSync();
        final table = tablesOfBytes(bytes);
        if (table == null || table.isEmpty) continue;
        final scene = BdScene(table);
        final drawable = scene.drawable;
        final raster = await rasteriseBlockDiagram(
          table,
          primIcons: icons,
          scale: 1.0,
          margin: 2,
          scene: scene,
        );
        scene.dispose();
        if (raster == null) continue;
        final reference = await decodeReferenceImage(bytes);
        if (!reference.snippetCropped) {
          reference.image.dispose();
          raster.image.dispose();
          continue;
        }
        final result = await compareToReference(
          raster.image,
          reference.image,
          lockScale: 1.0 / raster.scale,
          anchorRects: bdStructureAnchorRects(scene, raster),
          exactRects: bdPrimIconStampRects(scene, raster),
        );
        final reg = result.registration;
        final refPx = (await reference.image.toByteData())!.buffer
            .asUint8List();
        for (var i = 0; i < refPx.length; i += 4) {
          final canonical = BdColorAlias.canonicalRgb(
            (refPx[i] << 16) | (refPx[i + 1] << 8) | refPx[i + 2],
          );
          refPx[i] = canonical >> 16;
          refPx[i + 1] = (canonical >> 8) & 0xff;
          refPx[i + 2] = canonical & 0xff;
        }
        final rw = reference.image.width;
        final rh = reference.image.height;
        final hits = <(String, int, int, int, int, bool)>[];
        final bias = <(int, int), int>{};
        for (final o in drawable) {
          final b = o.bounds;
          if (b == null) continue;
          final base = sceneIconKey(o);
          if (base == null) continue;
          final key = base >= 0 ? sceneIconId(o, scene: table) : base;
          if (key == null) continue;
          final art = icons[key];
          if (art == null) continue;
          final aw = art.width, ah = art.height;
          final bw = b.width.toInt(), bh = b.height.toInt();
          final cx = (b.left - raster.content.left + reg.dx).round();
          final cy = (b.top - raster.content.top + reg.dy).round();
          final px0 = cx + ((bw - aw) / 2).floor();
          final py0 = cy + ((bh - ah) / 2).floor();
          final kn = base >= 0 ? 'prim$base' : 'class${-base}';
          (int, int)? nearest;
          var tied = false;
          (int, int, int)? leastCovered;
          for (final px in [artBytes[key], greyBytes[key]]) {
            if (px == null) continue;
            for (var oy = cy - 4; oy <= cy + bh - ah + 4; oy++) {
              for (var ox = cx - 4; ox <= cx + bw - aw + 4; ox++) {
                final dx = ox - px0, dy = oy - py0;
                if (ox < 0 || oy < 0 || ox + aw > rw || oy + ah > rh) continue;
                if (nearest != null &&
                    dx.abs() + dy.abs() > nearest.$1.abs() + nearest.$2.abs()) {
                  continue;
                }
                var opaque = 0, covered = 0;
                for (var y = 0; y < ah && covered >= 0; y++) {
                  for (var x = 0; x < aw; x++) {
                    final a = (y * aw + x) * 4;
                    if (px[a + 3] == 0) continue;
                    opaque++;
                    final r = ((oy + y) * rw + (ox + x)) * 4;
                    if (px[a] == refPx[r] &&
                        px[a + 1] == refPx[r + 1] &&
                        px[a + 2] == refPx[r + 2]) {
                      continue;
                    }
                    final rgb =
                        (refPx[r] << 16) | (refPx[r + 1] << 8) | refPx[r + 2];
                    if (!isForeignInk(kn, rgb)) {
                      covered = -1;
                      break;
                    }
                    covered++;
                  }
                }
                if (covered < 0 ||
                    covered * kCensusCoverDenominator > opaque ||
                    _nearerAnotherNode(
                      drawable,
                      o,
                      b,
                      raster,
                      reg,
                      ox,
                      oy,
                      aw,
                      ah,
                    )) {
                  continue;
                }
                if (covered == 0) {
                  tied =
                      nearest != null &&
                      dx.abs() + dy.abs() ==
                          nearest.$1.abs() + nearest.$2.abs();
                  nearest = (dx, dy);
                } else if (leastCovered == null ||
                    covered < leastCovered.$1 ||
                    covered == leastCovered.$1 &&
                        dx.abs() + dy.abs() <
                            leastCovered.$2.abs() + leastCovered.$3.abs()) {
                  leastCovered = (covered, dx, dy);
                }
              }
            }
          }
          if (tied) continue;
          final found =
              nearest ??
              (leastCovered == null
                  ? null
                  : (leastCovered.$2, leastCovered.$3));
          if (found case (final dx, final dy)) {
            final covered = nearest == null;
            hits.add((kn, px0 + dx - cx, py0 + dy - cy, dx, dy, covered));
            if (!covered && aw == bw && ah == bh) {
              bias[(dx, dy)] = (bias[(dx, dy)] ?? 0) + 1;
            }
          }
        }
        reference.image.dispose();
        raster.image.dispose();
        final snipBias = bias.isEmpty
            ? (0, 0)
            : (bias.entries.toList()
                    ..sort((a, b) => b.value.compareTo(a.value)))
                  .first
                  .key;
        for (final (kn, boxDx, boxDy, _, _, covered) in hits) {
          final place = (boxDx - snipBias.$1, boxDy - snipBias.$2);
          final into = (covered ? coveredCensus : census)[kn] ??= {};
          into[place] = (into[place] ?? 0) + 1;
        }
      }
      for (final e in coveredCensus.entries) {
        census.putIfAbsent(e.key, () => e.value);
      }
      final conflicts = <String>[];
      final entries = <String>[];
      final keys = census.keys.toList()
        ..sort((a, b) {
          final ac = a.startsWith('class'), bc = b.startsWith('class');
          if (ac != bc) return ac ? -1 : 1;
          return int.parse(
            a.replaceAll(RegExp(r'\D'), ''),
          ).compareTo(int.parse(b.replaceAll(RegExp(r'\D'), '')));
        });
      for (final kn in keys) {
        final c = census[kn]!;
        if (c.length > 1) {
          conflicts.add('$kn: $c');
          continue;
        }
        final e = c.entries.first;
        entries.add(
          "  '$kn': (dx: ${e.key.$1}, dy: ${e.key.$2}), // x${e.value}",
        );
      }
      expect(
        entries.length,
        greaterThan(40),
        reason: 'census found too few placements to trust a rewrite',
      );
      expect(
        conflicts,
        isEmpty,
        reason:
            'non-unanimous placements (fix the assets or the model):\n'
            '${conflicts.join('\n')}',
      );
      final appDir = '${repoRoot().path}/apps/labwright_vi_inspector';
      final catalogFile = File('$appDir/lib/src/prim_icon_catalog.dart');
      final existing = catalogFile.readAsStringSync();
      const beginMark = '// GENERATED-PLACEMENT-BEGIN\n';
      const endMark = '// GENERATED-PLACEMENT-END';
      final begin = existing.indexOf(beginMark) + beginMark.length;
      final end = existing.indexOf(endMark);
      final only = enabled == '1'
          ? const <String>{}
          : enabled.split(',').map((key) => key.trim()).toSet();
      final rows = only.isEmpty
          ? entries
          : _rowsWithReplacements(
              existing.substring(begin, end),
              entries,
              only,
            );
      catalogFile.writeAsStringSync(
        '${existing.substring(0, begin)}'
        'const Map<String, ({int dx, int dy})> kPrimIconPlacement = {\n'
        '${rows.join('\n')}\n'
        '};\n'
        '${existing.substring(end)}',
      );
      // ignore: avoid_print
      print(
        only.isEmpty
            ? 'wrote ${entries.length} measured placements'
            : 're-measured ${only.join(', ')}; every other row is untouched',
      );
    });
  }, timeout: const Timeout(Duration(minutes: 12)));
}

/// The largest share of an art's pixels foreign ink (a wire, a coercion dot) may cover in the
/// reference for the position to count: one in [kCensusCoverDenominator].
const int kCensusCoverDenominator = 5;

/// Whether the art matched at ([ox], [oy]) in the reference sits nearer the centre of another
/// drawn node's box than [own]'s, as a stacked neighbour's art does.
bool _nearerAnotherNode(
  List<SceneObject> drawable,
  SceneObject own,
  Rect b,
  BdRaster raster,
  BdRegistration reg,
  int ox,
  int oy,
  int aw,
  int ah,
) {
  final artX = ox + aw / 2, artY = oy + ah / 2;
  double distanceTo(Rect box) {
    final cx = (box.left + box.right) / 2 - raster.content.left + reg.dx;
    final cy = (box.top + box.bottom) / 2 - raster.content.top + reg.dy;
    return (cx - artX).abs() + (cy - artY).abs();
  }

  final ownDistance = distanceTo(b);
  for (final other in drawable) {
    if (identical(other, own) || other.role != LwClassRole.node) continue;
    final box = other.bounds;
    if (box == null || box.width <= 0 || box.height <= 0) continue;
    if (distanceTo(box) < ownDistance) return true;
  }
  return false;
}

List<String> _rowsWithReplacements(
  String committed,
  List<String> fresh,
  Set<String> only,
) {
  String? keyOf(String row) =>
      RegExp(r"^\s*'([a-z0-9_]+)':").firstMatch(row)?.group(1);
  final replacements = <String, String>{
    for (final row in fresh)
      if (keyOf(row) case final key? when only.contains(key)) key: row,
  };
  final rows = <String>[];
  for (final row in committed.split('\n')) {
    final key = keyOf(row);
    if (key == null) continue;
    if (!only.contains(key)) {
      rows.add(row);
      continue;
    }
    if (replacements.remove(key) case final replacement?) rows.add(replacement);
  }
  rows.addAll(replacements.values);
  return rows;
}
