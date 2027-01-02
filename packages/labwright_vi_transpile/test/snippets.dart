import 'package:labwright_vi_transpile/labwright_vi_transpile.dart';

import '../../../tool/corpus.dart';

export '../../../tool/corpus.dart';

LvViUnit snippetUnit(String name) =>
    LvViUnit.parse(snippetPng('$name.png').readAsBytesSync(), fileName: '$name.vi', source: LwDocSource.snippet)!;

LwDocument snippetDoc(String name) => snippetUnit(name).document;

List<String> corpusViPaths() => [for (final file in corpusFiles(corpusVi, '.vi')) file.path];
