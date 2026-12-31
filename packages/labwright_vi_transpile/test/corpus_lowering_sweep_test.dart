@Tags(['corpus'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:labwright_project/labwright_project.dart' show LvKnownProperty, LvProjectIndex;
import 'package:labwright_vi_transpile/labwright_vi_transpile.dart';
import 'package:test/test.dart';

import 'snippets.dart';

const Map<String, String> kSnippetLoweringOutcomes = {
  'ClassChildren': 'structure',
  'ClassesInMemory': 'primitive',
  'Config_Dump': 'primitive',
  'Config_Dump2': 'structure',
  'Config_Escape': 'primitive',
  'Config_Load': 'structure',
  'Config_Load2': 'foreignCall',
  'Excel_Cell_to_RowCol': 'primitive',
  'Excel_Cell_to_Value': 'wireType',
  'Excel_Read_XLSX': 'constantValue',
  'Excel_Variant_Elements': 'subViCall',
  'Export Palette Image WMF': 'wireType',
  'FileReadOnly': 'primitive',
  'GenerateTree': 'wireType',
  'GetCurrentDirectory': 'foreignCall',
  'IconHeader': 'wireType',
  'MD5': 'lowered',
  'PNG CRC32': 'lowered',
  'Page1': 'structure',
  'Pages': 'structure',
  'ProjectItems': 'viServerReference',
  'Read Library Version': 'primitive',
  'Read VI Blocks': 'primitive',
  'Resolve Library Path': 'primitive',
  'Resolve Path': 'primitive',
  'ReverseBitsVim': 'lowered',
  'Symbols1Bit': 'constantValue',
  'Tokenize URL': 'primitive',
  'VI Tree': 'lowered',
  'VISA_InterfaceType': 'primitive',
  'VISA_Open2': 'primitive',
  'VISA_Query': 'primitive',
  'WriteConsole': 'foreignCall',
  'basic': 'lowered',
  'broken_wires_only': 'wireDirection',
  'crc16': 'primitive',
  'crc32': 'primitive',
  'crc32_lookup_table': 'lowered',
  'crc8': 'lowered',
  'decorations_only': 'lowered',
  'example': 'viServerReference',
  'fg': 'structure',
  'large': 'constantValue',
  'missing_terminal': 'wireDirection',
  'sub_vi_missing': 'subViCall',
  'vi_lib_dependency': 'subViCall',
};

const LwObjectClass kLvInPlaceElementClass = LwObjectClass.inPlaceElementStructure;

const Set<LwObjectClass> kLvInPlaceElementBorderClasses = {
  kLvDataValueRefBorderClass,
  LwObjectClass.decomposeClusterNode,
  LwObjectClass.decomposeArrayNode,
  LwObjectClass.decomposeMatchNode,
};

const LwObjectClass kLvDataValueRefBorderClass = LwObjectClass.decomposeDataValRefNode;

const Map<String, int> kCorpusInPlaceElement = {
  'ipe.blocked': 525,
  'ipe.blocked.identifiedOnly': 427,
  'ipe.blocked.undecodedAccess': 98,
  'ipe.border.0x14f': 166,
  'ipe.border.0x150': 428,
  'ipe.border.0x152': 98,
  'ipe.border.0x153': 1424,
  'ipe.structures': 916,
  'ipe.vis': 717,
};

const Map<String, int> kSnippetPrimReviewList = {
  'node class 0x8c': 20,
  'Join Numbers (primResID 1171)': 11,
  'node class 0x105': 16,
  'node class 0x6a': 12,
  'Scan Value (primResID 1534)': 11,
  'node class 0xa9': 15,
  'Read From Binary File (primResID 8051)': 11,
};

const Map<String, int> kMd5Blockers = <String, int>{};

const Map<String, String> kSnippetThreadedDifferences = <String, String>{};

const Map<String, int> kCorpusLoweringSweep = {
  'call': 19689,
  'call.calleeMissing': 6476,
  'call.noPane': 523,
  'call.paneMatched': 11872,
  'call.paneWidthMismatch': 290,
  'call.unnamed': 27,
  'call.via.link': 10239,
  'call.via.name': 2446,
  'call.via.vilib': 501,
  'decl': 12885,
  'decl.anonymous': 3,
  'decl.cluster': 10829,
  'decl.displacedMember': 72,
  'decl.enum': 2056,
  'decl.suffixed': 749,
  'decl.unnamedMember': 65,
  'decl.vi': 3929,
  'exceptions.caseSelector': 62,
  'exceptions.constantValue': 813,
  'exceptions.foreignCall': 390,
  'exceptions.lowered': 971,
  'exceptions.primitive': 1682,
  'exceptions.structure': 1360,
  'exceptions.subViCall': 801,
  'exceptions.tunnelCoercion': 5,
  'exceptions.unboundValue': 14,
  'exceptions.unwiredTerminal': 146,
  'exceptions.variable': 135,
  'exceptions.viServerReference': 101,
  'exceptions.wireDirection': 6,
  'exceptions.wireType': 983,
  'foreign.noLibrary': 55,
  'foreign.node': 916,
  'foreign.vi': 433,
  'idx': 3487,
  'idx.groupFirstIndex': 107,
  'idx.groupLastIndex': 130,
  'idx.irregular': 1,
  'idx.rank1Index': 2271,
  'idx.regular': 3486,
  'modes.differ': 419,
  'modes.same': 552,
  'pane.0x103.differs': 129,
  'pane.0x103.equal': 15,
  'pane.0x104.differs': 297,
  'pane.0x104.equal': 1460,
  'pane.0x124.differs': 43,
  'pane.0x124.equal': 171,
  'pane.0x31.differs': 76,
  'pane.0x31.equal': 19828,
  'pane.0xc5.equal': 162,
  'term.calleeUntyped': 8718,
  'term.dirAgree': 44560,
  'term.resolved': 44560,
  'term.typeAgree': 34023,
  'term.typeDisagree': 1819,
  'term.unresolved': 342,
  'term.wired': 44902,
  'threaded.caseSelector': 62,
  'threaded.constantValue': 813,
  'threaded.foreignCall': 390,
  'threaded.lowered': 971,
  'threaded.primitive': 1682,
  'threaded.structure': 1360,
  'threaded.subViCall': 801,
  'threaded.tunnelCoercion': 5,
  'threaded.unboundValue': 14,
  'threaded.unwiredTerminal': 146,
  'threaded.variable': 135,
  'threaded.viServerReference': 101,
  'threaded.wireDirection': 6,
  'threaded.wireType': 983,
  'vi': 7469,
};

const Map<String, ({int vis, int nodes, int sole})> kCorpusPrimReviewList = {
  'node class 0x8c': (vis: 1400, nodes: 8276, sole: 148),
  'node class 0x34': (vis: 824, nodes: 1862, sole: 100),
  'Close Reference (primResID 8011)': (vis: 787, nodes: 3113, sole: 15),
  'node class 0xa9': (vis: 710, nodes: 2711, sole: 53),
  'node class 0xd6': (vis: 416, nodes: 2660, sole: 11),
  'To More Specific Class (primResID 8016)': (vis: 375, nodes: 889, sole: 58),
  'Strip Path (primResID 1420)': (vis: 361, nodes: 846, sole: 11),
  'node class 0xbd': (vis: 320, nodes: 631, sole: 28),
  'Variant To Data (primResID 8003)': (vis: 272, nodes: 530, sole: 24),
  'Open VI Reference (primResID 8010)': (vis: 256, nodes: 457, sole: 5),
  'node class 0x14a': (vis: 232, nodes: 397, sole: 3),
  'node class 0x170': (vis: 225, nodes: 385, sole: 0),
  'node class 0xeb': (vis: 206, nodes: 234, sole: 7),
  'Unregister For Events (primResID 2076)': (vis: 188, nodes: 210, sole: 0),
  'Call Chain (primResID 1999)': (vis: 166, nodes: 167, sole: 80),
  'Search and Replace String (primResID 3914)': (vis: 157, nodes: 267, sole: 18),
  'Greater Or Equal? (primResID 1103)': (vis: 155, nodes: 216, sole: 21),
  'Get Variant Attribute (primResID 8205)': (vis: 154, nodes: 308, sole: 47),
  'Enqueue Element (primResID 9111)': (vis: 153, nodes: 319, sole: 8),
  'Boolean To (0,1) (primResID 1167)': (vis: 151, nodes: 555, sole: 30),
};

const ({int libraries, int entryPoints}) kCorpusForeignCalls = (libraries: 52, entryPoints: 489);

const int kCorpusReviewListFloor = 150;

const ({int identities, int nodes, int vis}) kCorpusPrimTotals = (identities: 239, nodes: 34592, vis: 13523);

const int kReviewListFloor = 10;

const ({int identities, int nodes}) kReviewListTotals = (identities: 79, nodes: 289);

const ({int vis, int sources}) kEmittedSources = (vis: 971, sources: 604);

({Map<String, int> tally, Set<String> sources, Map<String, int> prims, Set<String> foreign}) sweepLoweringChunk(
  (List<String>, Map<String, String>) input,
) {
  final (paths, index) = input;
  final tally = <String, int>{};
  final emitted = <String>{};
  final prims = <String, int>{};
  final foreign = <String>{};
  void bump(String key) => tally[key] = (tally[key] ?? 0) + 1;
  final units = <String, LvViUnit?>{};
  var builds = <LvViUnit, ({LvDataflow? dataflow, LvRefusal? refusal})>{};
  var registry = LvDeclarations();
  final libraries = LvProjectIndex.scan(corpusVi);
  LvViUnit? load(String path, String fileName) => units.putIfAbsent(
    path,
    () => LvViUnit.parse(
      File(path).readAsBytesSync(),
      fileName: fileName,
      path: path,
      source: path.endsWith('.png') ? LwDocSource.snippet : LwDocSource.rsrc,
    ),
  );
  LvViUnit? resolveByName(String name) {
    final path = index[name.toLowerCase()];
    return path == null ? null : load(path, name);
  }

  ({LvViUnit? unit, String how}) resolveCallee(LvCallee callee) {
    if ((callee.link, callee.caller.path) case (final link?, final viPath?)) {
      final linked = libraries.fileOfLink(
        qualifiedName: link.qualifiedName,
        relativePath: link.path.kind == LwPathKind.relative ? link.path.components.toList() : null,
        viPath: viPath,
      );
      if (linked != null && File(linked).existsSync()) return (unit: load(linked, callee.fileName), how: 'link');
    }
    return (unit: resolveByName(callee.fileName), how: 'name');
  }

  LvViUnit? resolve(LvCallee callee) => resolveCallee(callee).unit;

  final classData = <String, LwDocument?>{};
  LwDocument? resolveClass(List<String> qualifiedName) => classData.putIfAbsent(qualifiedName.join(':'), () {
    final path = libraries.fileOf(qualifiedName);
    if (path == null) return null;
    try {
      final control = libraries.libraries[path]?.value(LvKnownProperty.flattenedPrivateDataCtl);
      return control == null ? null : LwDocument.parse(control.bytes);
    } catch (_) {
      return null;
    }
  });

  final paneWidths = <String, int?>{};
  int? paneWidth(String name) => paneWidths.putIfAbsent(name.toLowerCase(), () {
    final path = index[name.toLowerCase()];
    if (path == null) return null;
    try {
      final document = LwDocument.parse(File(path).readAsBytesSync());
      final width = document.doc.vi?.types.connectorPane?.function?.parameters.length ?? 0;
      document.release();
      return width;
    } on LwException {
      return null;
    }
  });

  final sinksOf = <LvViUnit, Set<int>>{};
  Set<int> sinks(LvViUnit unit) => sinksOf.putIfAbsent(
    unit,
    () => {
      for (final object in _diagramObjects(unit))
        if (object.terminalHolder?.direction == LwTerminalHolderDirection.sink) object.oid,
    },
  );

  ({LvDataflow? dataflow, LvRefusal? refusal}) buildOf(LvViUnit unit) =>
      builds.putIfAbsent(unit, () => buildLvDataflow(unit, declarations: registry, resolveClass: resolveClass));

  LvDataflow? flowOf(LvViUnit unit) => buildOf(unit).dataflow;

  void bindCall(LvDataflow flow, LvViUnit caller, LvSubViUnit call) {
    bump('call');
    if (call.calleeName == null) return bump('call.unnamed');
    final name = call.calleeName!;
    final link = call.link;
    final path = link?.path;
    final symbolic = path == null || path.kind == LwPathKind.none
        ? caller.links.isEmpty
        : path.base == LwPathBase.viLib;
    if (lvVilibVis.containsKey(name.toLowerCase()) && symbolic) return bump('call.via.vilib');
    final resolved = resolveCallee(LvCallee(caller: caller, fileName: name, link: link));
    final callee = resolved.unit;
    if (callee == null) return bump('call.calleeMissing');
    bump('call.via.${resolved.how}');
    if (callee.paneWidth == 0) return bump('call.noPane');
    if (callee.paneWidth != call.panePorts.length) return bump('call.paneWidthMismatch');
    bump('call.paneMatched');
    final calleeFlow = flowOf(callee);
    for (var pane = 0; pane < call.panePorts.length; pane++) {
      final holder = call.panePorts[pane];
      final into = flow.into(holder), outOf = flow.outOf(holder);
      if (into == null && outOf == null) continue;
      bump('term.wired');
      final terminal = callee.paneTerminal(pane);
      if (terminal == null) {
        bump('term.unresolved');
        continue;
      }
      bump('term.resolved');
      bump((into != null) == !sinks(callee).contains(terminal) ? 'term.dirAgree' : 'term.dirDisagree');
      final declared = calleeFlow == null ? null : (calleeFlow.into(terminal) ?? calleeFlow.outOf(terminal))?.type;
      if (declared == null) {
        bump('term.calleeUntyped');
        continue;
      }
      bump(declared.dartType == (into ?? outOf)!.type.dartType ? 'term.typeAgree' : 'term.typeDisagree');
    }
  }

  void censusInPlaceElement(LvViUnit unit, LvRefusal? refusal) {
    var structures = 0;
    final border = <int>[];
    final classOf = <int, LwObjectClass>{};
    for (final object in _diagramObjects(unit)) {
      classOf[object.oid] = object.class$;
      if (object.class$ == kLvInPlaceElementClass) structures++;
      if (kLvInPlaceElementBorderClasses.contains(object.class$)) border.add(object.class$.value);
    }
    if (structures == 0) return;
    bump('ipe.vis');
    for (var i = 0; i < structures; i++) {
      bump('ipe.structures');
    }
    for (final code in border) {
      bump('ipe.border.0x${code.toRadixString(16)}');
    }
    final blocked =
        refusal != null && refusal.kind == LvRefusalKind.structure && classOf[refusal.oid] == kLvInPlaceElementClass;
    if (!blocked) return;
    bump('ipe.blocked');
    bump(
      border.every((code) => code == kLvDataValueRefBorderClass.value)
          ? 'ipe.blocked.identifiedOnly'
          : 'ipe.blocked.undecodedAccess',
    );
  }

  void censusDeclarations(LvViUnit unit) {
    final registry = LvDeclarations();
    for (final object in _diagramObjects(unit)) {
      final carried = object.wire?.type;
      if (carried == null) continue;
      final element = carried.resolved.array?.element ?? carried;
      if (element.resolved.code != LwTypeCode.cluster) continue;
      mapLvType(element, 0, registry);
    }
    final declarations = registry.all.toList();
    if (declarations.isEmpty) return;
    bump('decl.vi');
    for (final declaration in declarations) {
      bump('decl');
      bump(declaration.isEnum ? 'decl.enum' : 'decl.cluster');
      if (declaration.name != declaration.preferredName) bump('decl.suffixed');
      if (declaration.label == null) bump('decl.anonymous');
      if (declaration.undeclarable != null) bump('decl.noItems');
      if (declaration.fields.any((field) => field.label == null)) bump('decl.unnamedMember');
      final labels = [for (final field in declaration.fields) field.label];
      final named = LvNaming.declarationFields(labels);
      for (var index = 0; index < labels.length; index++) {
        if (named[index] != LvNaming.declarationFields([labels[index]]).single) bump('decl.displacedMember');
      }
    }
  }

  void censusIndexArrays(LvViUnit unit) {
    for (final object in _diagramObjects(unit)) {
      if (object.class$.value != LvNodeClass.indexArray.code) continue;
      bump('idx');
      final roles = [
        for (final holder in object.node!.terminals) holder.terminalHolder!.dcoRef?.objFlagsWord ?? 0,
      ];
      bump(_indexArrayShape(roles) ? 'idx.regular' : 'idx.irregular');
      for (final role in roles) {
        if (role == LvArrayTerminalRole.singleIndex) bump('idx.rank1Index');
        if (role == LvArrayTerminalRole.groupFirst) bump('idx.groupFirstIndex');
        if (role == LvArrayTerminalRole.groupLast) bump('idx.groupLastIndex');
      }
    }
  }

  void walk(LvDataflow flow, LvViUnit caller, LvRegion region) {
    for (final unit in region.units) {
      if (unit is LvSubViUnit) bindCall(flow, caller, unit);
      if (unit is LvStructUnit) {
        for (final frame in unit.frames) {
          walk(flow, caller, frame);
        }
      }
    }
  }

  void censusPrimitives(LvViUnit unit) {
    final here = <String, int>{};
    for (final object in _diagramObjects(unit)) {
      if (!_isLoweredNode(object)) continue;
      final primResId = object.primitive?.primResId;
      final op = primResId == null ? null : PrimOp.of(primResId);
      if (lvPrimHasRule(op: op, classCode: object.class$.value, primResId: primResId)) continue;
      final key = _reviewKey(op, primResId, object.class$.value);
      here[key] = (here[key] ?? 0) + 1;
    }
    for (final entry in here.entries) {
      prims['nodes|${entry.key}'] = (prims['nodes|${entry.key}'] ?? 0) + entry.value;
      prims['vis|${entry.key}'] = (prims['vis|${entry.key}'] ?? 0) + 1;
    }
    if (here.length == 1) {
      prims['sole|${here.keys.single}'] = (prims['sole|${here.keys.single}'] ?? 0) + 1;
    }
  }

  void censusCallPaneWidths(LvViUnit unit) {
    for (final object in _diagramObjects(unit)) {
      final call = object.subVi;
      if (call == null) continue;
      final name = lvLabelText(call.node.label).trim().toLowerCase();
      if (!(name.endsWith('.vi') || name.endsWith('.vim'))) continue;
      final width = paneWidth(name);
      if (width == null || width == 0) continue;
      final tag = 'pane.0x${object.class$.value.toRadixString(16)}';
      bump(call.node.terminals.length == width ? '$tag.equal' : '$tag.differs');
    }
  }

  void censusForeignCalls(LvViUnit unit) {
    var here = 0;
    for (final object in _diagramObjects(unit)) {
      final call = object.callLibrary;
      if (call == null) continue;
      here++;
      bump('foreign.node');
      final library = lvForeignCallLibrary(object);
      final entry = call.nodeName.isEmpty ? null : call.nodeName;
      if (library == null) bump('foreign.noLibrary');
      if (entry == null) bump('foreign.noEntryPoint');
      if (library != null) foreign.add('lib|$library');
      if (entry != null) foreign.add('entry|$entry');
    }
    if (here > 0) bump('foreign.vi');
  }

  for (final path in paths) {
    final unit = load(path, path.split(Platform.pathSeparator).last);
    if (unit == null) continue;
    bump('vi');
    censusPrimitives(unit);
    censusCallPaneWidths(unit);
    censusForeignCalls(unit);
    builds = <LvViUnit, ({LvDataflow? dataflow, LvRefusal? refusal})>{};
    registry = LvDeclarations();
    censusDeclarations(unit);
    censusIndexArrays(unit);
    final built = buildOf(unit);
    censusInPlaceElement(unit, built.refusal);
    if (built.dataflow case final flow?) walk(flow, unit, flow.root);
    final sources = <String?>[];
    for (final mode in LvErrorMode.values) {
      final result = emitLvLibrary(
        unit,
        functionName: 'lowered',
        errorMode: mode,
        resolveSubVi: resolve,
        resolveClass: resolveClass,
      );
      bump('${mode.name}.${result.refusal?.kind.name ?? 'lowered'}');
      sources.add(result.source);
      if (mode == LvErrorMode.exceptions && result.source != null) emitted.add(result.source!);
    }
    if (sources.every((source) => source != null)) {
      bump(sources.first == sources.last ? 'modes.same' : 'modes.differ');
    }
  }
  return (tally: tally, sources: emitted, prims: prims, foreign: foreign);
}

Iterable<LwObject> _diagramObjects(LvViUnit unit) sync* {
  final pending = [unit.vi.blockDiagram.root!];
  while (pending.isNotEmpty) {
    final object = pending.removeLast();
    yield object;
    pending.addAll(object.children.toList().reversed);
  }
}

const Set<LwObjectKind> _loweredKinds = {
  LwObjectKind.primitive,
  LwObjectKind.node,
  LwObjectKind.compoundArithmetic,
  LwObjectKind.bundleByName,
  LwObjectKind.propertyNode,
  LwObjectKind.invokeNode,
};

bool _isLoweredNode(LwObject object) =>
    object.class$ == LwObjectClass.xnode ||
    (_loweredKinds.contains(object.kind) &&
        object.class$ != LwObjectClass.sourceNode &&
        !(kLvInPlaceElementBorderClasses.contains(object.class$) &&
            object.owner?.owner?.class$ == kLvInPlaceElementClass));

Future<({Map<String, int> tally, Set<String> sources, Map<String, int> prims, Set<String> foreign})> corpusSweep(
  Directory corpus,
) => _corpusSweep ??= _runCorpusSweep();

Future<({Map<String, int> tally, Set<String> sources, Map<String, int> prims, Set<String> foreign})>? _corpusSweep;

Future<({Map<String, int> tally, Set<String> sources, Map<String, int> prims, Set<String> foreign})>
_runCorpusSweep() async {
  final paths = corpusViPaths();
  final index = <String, String>{};
  for (final path in paths) {
    index.putIfAbsent(path.split(Platform.pathSeparator).last.toLowerCase(), () => path);
  }
  final workers = (Platform.numberOfProcessors - 2).clamp(1, 16);
  final chunks = List.generate(workers, (_) => <String>[]);
  for (var i = 0; i < paths.length; i++) {
    chunks[i % workers].add(paths[i]);
  }
  final results = await Future.wait(chunks.map((chunk) => Isolate.run(() => sweepLoweringChunk((chunk, index)))));
  final tally = <String, int>{};
  final sources = <String>{};
  final prims = <String, int>{};
  final foreign = <String>{};
  for (final result in results) {
    result.tally.forEach((key, value) => tally[key] = (tally[key] ?? 0) + value);
    result.prims.forEach((key, value) => prims[key] = (prims[key] ?? 0) + value);
    sources.addAll(result.sources);
    foreign.addAll(result.foreign);
  }
  return (tally: tally, sources: sources, prims: prims, foreign: foreign);
}

void main() {
  final snippets = kSnippetLoweringOutcomes.keys.toList();

  test('every tracked snippet lowers, or refuses for its pinned reason', () {
    final measured = <String, String>{};
    for (final name in snippets) {
      final result = emitLvFunction(snippetDoc(name), functionName: 'lowered', sourceNote: name);
      measured[name] = result.refusal?.kind.name ?? 'lowered';
      if (result.refusal == null) {
        expect(result.source, contains(' lowered('), reason: '$name emitted no function');
      }
    }
    expect(measured, kSnippetLoweringOutcomes);
    expect(
      measured.values.where((outcome) => outcome == 'lowered').length,
      kSnippetLoweringOutcomes.values.where((outcome) => outcome == 'lowered').length,
    );
  });

  test('the threaded error mode changes only the VIs that carry an error cluster', () {
    final measured = <String, String>{};
    for (final name in snippets) {
      final result = emitLvFunction(
        snippetDoc(name),
        functionName: 'lowered',
        sourceNote: name,
        errorMode: LvErrorMode.threaded,
      );
      final outcome = result.refusal?.kind.name ?? 'lowered';
      if (outcome != kSnippetLoweringOutcomes[name]) measured[name] = outcome;
    }
    expect(measured, kSnippetThreadedDifferences);
  });

  test('MD5 refuses on exactly the nodes it is pinned to refuse on', () {
    final unit = snippetUnit('MD5');
    final flow = buildLvDataflow(LvViUnit(fileName: unit.fileName, document: unit.document, links: const [])).dataflow!;
    final measured = <String, int>{};
    void bump(String key) => measured[key] = (measured[key] ?? 0) + 1;
    void walk(LvRegion region) {
      for (final node in region.units) {
        switch (node) {
          case LvStructUnit():
            final selector = node.terminals.where((t) => t.role == LvTerminalRole.selector).firstOrNull;
            final outer = selector?.outerPort;
            final type = outer == null ? null : flow.into(outer)?.type;
            final twoWay = type != null && (type.isErrorCluster || type.carrier == LvCarrier.boolean);
            if (type != null && !twoWay && node.selectorRanges.isEmpty) {
              bump('caseSelector over ${type.dartType}');
            }
            for (final frame in node.frames) {
              walk(frame);
            }
          case LvPrimUnit():
            if (_loweringOf(node, flow) != null) continue;
            bump(_blockerKey(node));
          case LvConstUnit():
            final type = flow.outOf(node.port)?.type;
            if (type != null && !_constantHasValue(node, type)) bump('constantValue ${type.dartType}');
          case _:
            break;
        }
      }
    }

    walk(flow.root);
    printOnFailure(
      'measured:\n${[for (final key in measured.keys) "  '$key': ${measured[key]},"].join('\n')}',
    );
    expect(measured, kMd5Blockers);
  });

  test(
    'subVI calls bind through the connector pane, and both error modes sweep the corpus',
    () async {
      final measured = (await corpusSweep(corpusVi)).tally;
      printOnFailure(
        'measured:\n${[for (final key in measured.keys.toList()..sort()) "  '$key': ${measured[key]},"].join('\n')}',
      );
      expect(measured, {...kCorpusLoweringSweep, ...kCorpusInPlaceElement});
      expect(measured['term.dirDisagree'], isNull, reason: 'the pane binding contradicts the caller\'s own direction');
    },
  );

  test(
    'every emitted library analyzes clean at the recommended lint set, and compiles',
    () async {
      final swept = await corpusSweep(corpusVi);
      expect(
        (vis: swept.tally['exceptions.lowered'], sources: swept.sources.length),
        kEmittedSources,
        reason: 'the set of VIs that lower changed; re-pin it before reading the analyzer result',
      );
      final scratch = _scratchPackage(swept.sources);
      try {
        final analyzed = Process.runSync(_kDart, [
          'analyze',
          '--fatal-infos',
          '${scratch.path}/lib',
        ], workingDirectory: scratch.path);
        expect(analyzed.exitCode, 0, reason: 'the emitted code is not clean:\n${analyzed.stdout}${analyzed.stderr}');
        final compiled = Process.runSync(_kDart, [
          'compile',
          'kernel',
          'bin/all.dart',
          '-o',
          '${scratch.path}/all.dill',
        ], workingDirectory: scratch.path);
        expect(
          compiled.exitCode,
          0,
          reason: 'the emitted code does not compile:\n${compiled.stdout}${compiled.stderr}',
        );
      } finally {
        scratch.deleteSync(recursive: true);
      }
    },
  );

  test(
    'the corpus primitive review list is exactly what the whole corpus holds',
    () async {
      final prims = (await corpusSweep(corpusVi)).prims;
      final identities = <String>{for (final key in prims.keys) key.split('|').skip(1).join('|')};
      final measured = <String, ({int vis, int nodes, int sole})>{
        for (final identity in identities)
          identity: (
            vis: prims['vis|$identity'] ?? 0,
            nodes: prims['nodes|$identity'] ?? 0,
            sole: prims['sole|$identity'] ?? 0,
          ),
      };
      final ranked = identities.toList()
        ..sort((a, b) {
          final byVis = measured[b]!.vis.compareTo(measured[a]!.vis);
          return byVis != 0 ? byVis : a.compareTo(b);
        });
      final frequent = <String, ({int vis, int nodes, int sole})>{
        for (final identity in ranked)
          if (measured[identity]!.vis >= kCorpusReviewListFloor) identity: measured[identity]!,
      };
      printOnFailure(
        'measured:\n${[
          for (final identity in ranked) "  '$identity': (vis: ${measured[identity]!.vis}, "
                'nodes: ${measured[identity]!.nodes}, sole: ${measured[identity]!.sole}),',
        ].join('\n')}',
      );
      expect(frequent, kCorpusPrimReviewList);
      expect(
        (
          identities: identities.length,
          nodes: measured.values.fold(0, (sum, entry) => sum + entry.nodes),
          vis: measured.values.fold(0, (sum, entry) => sum + entry.vis),
        ),
        kCorpusPrimTotals,
        reason: 'the corpus review list moved; re-pin it against the measured corpus',
      );
    },
  );

  test(
    'every Call Library Function node names the library and entry point it calls',
    () async {
      final swept = await corpusSweep(corpusVi);
      final measured = (
        libraries: swept.foreign.where((entry) => entry.startsWith('lib|')).length,
        entryPoints: swept.foreign.where((entry) => entry.startsWith('entry|')).length,
      );
      printOnFailure('measured: $measured');
      expect(measured, kCorpusForeignCalls);
    },
  );

  test('the primitive review list is exactly what the snippet corpus holds', () {
    final counts = <String, int>{};
    for (final name in snippets) {
      for (final object in _diagramObjects(snippetUnit(name))) {
        if (!_isLoweredNode(object) && object.kind != LwObjectKind.callLibrary) continue;
        final classCode = object.class$.value;
        final primResId = object.primitive?.primResId;
        final op = primResId == null ? null : PrimOp.of(primResId);
        if (lvPrimHasRule(op: op, classCode: classCode, primResId: primResId)) continue;
        final key = _reviewKey(op, primResId, classCode);
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }
    final frequent = <String, int>{
      for (final entry in counts.entries)
        if (entry.value >= kReviewListFloor) entry.key: entry.value,
    };
    expect(frequent, kSnippetPrimReviewList);
    expect(
      (identities: counts.length, nodes: counts.values.fold(0, (sum, count) => sum + count)),
      kReviewListTotals,
      reason: 'the review list grew or shrank; re-pin it against the measured corpus',
    );
  });
}

final String _kDart = Platform.resolvedExecutable;

const String _kScratchPackageName = 'lv_emitted';

Directory _scratchPackage(Set<String> sources) {
  final dir = Directory.systemTemp.createTempSync('lv_emitted_');
  for (final sub in const ['lib', 'bin', '.dart_tool']) {
    Directory('${dir.path}/$sub').createSync();
  }
  final names = <String>[];
  for (final source in sources) {
    final name = 'vi_${names.length.toString().padLeft(4, '0')}.dart';
    File('${dir.path}/lib/$name').writeAsStringSync(source);
    names.add(name);
  }
  File('${dir.path}/bin/all.dart').writeAsStringSync(
    '${[
      for (var i = 0; i < names.length; i++) "import 'package:$_kScratchPackageName/${names[i]}' as vi$i;",
    ].join('\n')}\n\nvoid main() {}\n',
  );

  final configUri = Isolate.packageConfigSync!;
  final config = jsonDecode(File.fromUri(configUri).readAsStringSync()) as Map<String, dynamic>;
  final packages = (config['packages']! as List<dynamic>).cast<Map<String, dynamic>>();
  for (final package in packages) {
    package['rootUri'] = configUri.resolve(package['rootUri']! as String).toString();
  }
  final runtime = packages.firstWhere((package) => package['name'] == kLvRuntimePackage);
  packages.add({
    'name': _kScratchPackageName,
    'rootUri': dir.uri.toString(),
    'packageUri': 'lib/',
    'languageVersion': runtime['languageVersion'],
  });
  File('${dir.path}/.dart_tool/package_config.json').writeAsStringSync(jsonEncode(config));
  File('${dir.path}/pubspec.yaml').writeAsStringSync(
    'name: $_kScratchPackageName\n'
    'environment:\n  sdk: ^${runtime['languageVersion']}.0\n'
    'dependencies:\n  $kLvRuntimePackage: any\n',
  );
  File('${dir.path}/analysis_options.yaml').writeAsStringSync('include: package:lints/recommended.yaml\n');
  return dir;
}

List<String>? _loweringOf(LvPrimUnit node, LvDataflow flow) {
  List<LvPrimTerminal> terminals(List<int> ports, {required bool isInput}) => [
    for (final port in ports)
      if (isInput ? flow.into(port) : flow.outOf(port) case final edge?)
        LvPrimTerminal(
          port: port,
          type: edge.type,
          roleFlags: node.portRoleFlags[port] ?? 0,
          inverts: node.invertedPorts.contains(port),
          expression: 'x',
          memberName: node.portMemberName[port],
        ),
  ];
  return lvPrimLowering(
    LvPrimCall(
      op: node.op,
      primResId: node.primResId,
      classCode: node.classCode,
      inputs: terminals(node.inputPorts, isInput: true),
      outputs: terminals(node.outputPorts, isInput: false),
      outputPorts: [
        ...node.outputPorts,
        for (final port in node.inputPorts)
          if (flow.into(port) == null) port,
      ],
      portDrawnTop: node.portDrawnTop,
      requireImport: (_) {},
      names: LvNaming(),
      compoundOperation: node.compoundOperation,
      unbundles: node.unbundles,
    ),
  );
}

String _blockerKey(LvPrimUnit node) {
  if (node.op case final op?) return '${op.opName} (primResID ${op.id})';
  if (LvNodeClass.ofCode(node.classCode) case final nodeClass?) {
    return '${nodeClass.title} (class 0x${node.classCode.toRadixString(16)})';
  }
  if (node.primResId case final id?) return 'primResID $id';
  return 'node class 0x${node.classCode.toRadixString(16)}';
}

bool _constantHasValue(LvConstUnit node, LvWireType type) => type.dims == 0
    ? node.constant?.boolValue != null || node.constant?.text != null || node.constant?.numeric != null
    : node.constant?.array != null && node.constant?.arrayDims != null;

bool _indexArrayShape(List<int> roles) {
  if (roles.isEmpty || roles.first != LvArrayTerminalRole.array) return false;
  var at = 1;
  while (at < roles.length) {
    final head = roles[at];
    if (head != LvArrayTerminalRole.output && head != LvArrayTerminalRole.grownOutput) {
      return false;
    }
    at++;
    var rank = 0;
    var opensGroup = false;
    while (at < roles.length &&
        roles[at] != LvArrayTerminalRole.output &&
        roles[at] != LvArrayTerminalRole.grownOutput) {
      final role = roles[at++];
      if (rank++ == 0) opensGroup = role & LvArrayTerminalRole.groupFirst != 0;
      if (role & LvArrayTerminalRole.groupLast != 0) break;
    }
    if (rank == 0 || !opensGroup) return false;
  }
  return true;
}

String _reviewKey(PrimOp? op, int? primResId, int classCode) {
  if (op != null) return '${op.opName} (primResID ${op.id})';
  if (primResId != null) return 'primResID $primResId (name not decoded)';
  return 'node class 0x${classCode.toRadixString(16)}';
}
