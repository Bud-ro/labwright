import 'dart:io';
import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';

import '../../../tool/corpus.dart';
import 'corpus_vis.dart';

const int _fnvOffsetBasis = 0xcbf29ce484222325;
const int _fnvPrime = 0x100000001b3;
const String refusedDigest = 'refused';
const String _columnsFlag = '--columns';

int _fnv(int hash, Uint8List bytes) {
  for (var i = 0; i < bytes.length; i++) {
    hash = (hash ^ bytes[i]) * _fnvPrime;
  }
  return hash;
}

const int _wordBits = 32;
const int _hexDigitsPerWord = 8;

String _hex(int hash) => [
  hash >>> _wordBits,
  hash.toUnsigned(_wordBits),
].map((word) => word.toRadixString(16).padLeft(_hexDigitsPerWord, '0')).join();

Map<String, String> columnDigests(DocTables tables) {
  final digests = <String, String>{};
  visitColumns(tables, (name, column) => digests[name] = _hex(_fnv(_fnvOffsetBasis, Uint8List.sublistView(column))));
  return digests;
}

String docDigest(DocTables tables) {
  var hash = _fnvOffsetBasis;
  visitColumns(tables, (name, column) {
    final bytes = Uint8List.sublistView(column);
    hash = _fnv(hash, Uint8List.sublistView(Uint64List(1)..[0] = bytes.length));
    hash = _fnv(hash, bytes);
  });
  return _hex(hash);
}

String digestOfVi(Uint8List bytes) {
  try {
    return ViDoc.read(bytes, (doc) => docDigest(doc.tables));
  } on ViFormatException {
    return refusedDigest;
  }
}

File docDigestsFile() => File('${repoRoot().path}/packages/labwright_rsrc_parse/test/doc_digests.txt');

void main(List<String> args) {
  if (args case [_columnsFlag, final path]) {
    final digests = ViDoc.read(readCorpusVi(File(path)), (doc) => columnDigests(doc.tables));
    for (final MapEntry(key: name, value: digest) in digests.entries) {
      stdout.writeln('$digest $name');
    }
    return;
  }
  final digests = [
    for (final file in listCorpusVis(corpusVi, libraries: true)) digestOfVi(readCorpusVi(file)),
  ];
  docDigestsFile().writeAsStringSync('${digests.join('\n')}\n');
  stdout.writeln('doc digests: ${digests.length} containers');
}
