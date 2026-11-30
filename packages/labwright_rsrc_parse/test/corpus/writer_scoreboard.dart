import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import '../corpus_dirs.dart';

const _laws = {
  'attribute',
  'byteExact',
  'tiling',
  'contentTiling',
  'heapExact',
  'heapBugs',
  'dfdsExact',
  'dfdsContext',
  'roundTrip',
  'enveloped',
  'plain',
  'imageExact',
  'ancillary',
  'raster',
  'pngCrc',
  'rasterCopied',
  'rasterModel',
  'metafileExact',
};

bool _bytesEqual(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Map<String, int> _violations(CorpusVi vi) {
  final c = <String, int>{};
  if (isNonRsrcFixture(vi.path)) return c;
  final bytes = vi.bytes;
  void bad(String k, [int by = 1]) => c[k] = (c[k] ?? 0) + by;

  try {
    final a = attributeVi(bytes);
    if (!a.byteExact) bad('byteExact');
    if (a.modelBytes + a.copiedBytes != a.fileLength) bad('tiling');
    if (a.contentModelBytes + a.contentCopiedBytes != a.contentTotalBytes) bad('contentTiling');
    bad('heapBugs', a.heapModelBugs);
    bad('rasterCopied', a.imageInflatedCopiedBytes);
    bad('rasterModel', (a.imageInflatedBytes - a.imageInflatedModelBytes).abs());
  } catch (_) {
    bad('attribute');
  }

  final secs = vi.sections;
  if (secs == null) return c;

  final seenHeap = <int>{};
  for (final s in secs) {
    if (!isCompressedHeapPayload(s.stored) || !seenHeap.add(s.secRel)) continue;
    final inflated = inflateHeapPayload(s.stored);
    if (inflated == null) continue;
    final split = attributeHeapBody(inflated, s.tag);
    if (split.modelBytes + split.copiedBytes != inflated.length || split.modelBugs != 0) bad('heapExact');
  }

  final contexts = dataSpaceContexts(secs);
  final seenDfds = <int>{};
  for (final s in secs) {
    if (s.tag != 'DFDS' || !seenDfds.add(s.secRel)) continue;
    final body = inflateHeapPayload(s.stored) ?? s.stored;
    final ctx = contexts[s.index];
    if (ctx == null) {
      bad('dfdsContext');
      continue;
    }
    try {
      final res = serializeHeapBody(body, 'DFDS', ctx);
      if (!_bytesEqual(res.bytes, body) || res.copiedBytes != 0) bad('dfdsExact');
    } on AssertionError {
      bad('dfdsExact');
    }
  }

  final seenBlock = <int>{};
  for (final s in secs) {
    if (!seenBlock.add(s.secRel)) continue;
    final tag = BlockTag.of(s.tag);
    final inflated = inflateHeapPayload(s.stored);
    if (inflated != null && !(tag?.isEnveloped ?? false)) bad('enveloped');
    if (inflated == null && tag != null && tag.isEnveloped && !_alsoPlain.contains(tag)) bad('plain');
    if (tag == null || !tag.hasWriter) continue;
    Uint8List? modeled;
    try {
      modeled = serializeBlockPayload(s.tag, inflated ?? s.stored);
    } on AssertionError {
      modeled = null;
    }
    if (modeled == null) bad('roundTrip');
  }

  final seenImage = <int>{};
  for (final s in secs) {
    if ((s.tag != 'DSIM' && s.tag != 'MNGI') || !seenImage.add(s.secRel)) continue;
    final ViPngStream png;
    if (s.tag == 'MNGI') {
      png = ViPngStream(s.stored);
    } else if (ViDataSpaceImage(s.stored) case ViDataSpacePng(png: final stream)) {
      png = stream;
    } else {
      continue;
    }
    bad('pngCrc', png.accounting().chunkCount - png.accounting().crcVerified);
    final anc = png.ancillaryRoundTrips();
    bad('ancillary', anc.count - anc.ok);
    if (png.rasterRoundTrips() == false) bad('raster');
  }

  final seenMeta = <int>{};
  for (final s in secs) {
    if ((s.tag != 'PICT' && s.tag != 'WEMF') || !seenMeta.add(s.secRel)) continue;
    final meta = metafileFrame(s.tag, s.stored)!;
    if (meta.modelBytes + meta.copiedBytes != s.stored.length) bad('metafileExact');
  }
  return c;
}

// TODO: the LabVIEW 7.0 save trips the FTAB packed-name and CPST tiling asserts.
const kWriterViolations = <String, Map<String, int>>{
  'vi-corpus/sources/jdnichollsc__Automated-classrooms/LABORATORIOS.vi': {
    'attribute': 1,
    'dfdsContext': 1,
    'roundTrip': 3,
  },
};

const _alsoPlain = {BlockTag.tm80, BlockTag.vicd, BlockTag.dfds};

const writerScoreboardLaw = CorpusLaw('writer_scoreboard', _violations);

void writerScoreboardTests() {
  test('every VI obeys the writer laws', () async {
    expect(await writerScoreboardLaw.nonzero(_laws), kWriterViolations);
  });
}
