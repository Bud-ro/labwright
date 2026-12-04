import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:labwright_rsrc/src/native.dart';

const output = 'lib/src/tables.g.dart';
const _stableWord = 8;
const _reserved = {
  'assert', 'break', 'case', 'catch', 'class', 'const', 'continue', 'default', 'do', 'else', 'enum', 'extends', //
  'false', 'final', 'finally', 'for', 'if', 'in', 'is', 'new', 'null', 'rethrow', 'return', 'super', 'switch', //
  'this', 'throw', 'true', 'try', 'var', 'void', 'while', 'with',
};
const _enumMembers = {'values', 'index', 'hashCode', 'runtimeType', 'toString', 'noSuchMethod', 'value', 'bits', 'has'};
final _enumNames = <String>{};
const _tableMembers = {'length', 'rowBytes', 'document', 'tableId', 'field', 'rowSize', 'rowTable', 'rowIndex'};
const _renamed = {'field': 'field_index'};

final class _Field {
  _Field(this.name, this.doc, this.offset, this.size, this.type, this.refers, this.values);
  final String name;
  final String doc;
  final int offset;
  final int size;
  final String type;
  final int refers;
  final String? values;
  String get dart => _camel(_renamed[name] ?? name);
  String get upper => _pascal(_renamed[name] ?? name);
}

final class _Table {
  _Table(this.index, this.base, this.rowType, this.doc, this.rowSize, this.layer, this.fields);
  final int index;
  final String base;
  final String rowType;
  final String doc;
  final int rowSize;
  final String layer;
  final List<_Field> fields;
  String get className => 'Lw${_pascal(base)}Rows';
  String get builderName => 'Lw${_pascal(base)}Builder';
  String get handleName => _enumNames.contains('Lw${_pascal(base)}') ? 'Lw${_pascal(base)}Row' : 'Lw${_pascal(base)}';
  String get plural => _camel(_plural(base));
  bool get catalogue => layer == 'catalogue';
  bool get stored => layer == 'stored';
}

final class _Value {
  _Value(this.name, this.doc, this.value);
  final String name;
  final String doc;
  final int value;
}

final class _Enum {
  _Enum(this.type, this.isFlag);
  final String type;
  final bool isFlag;
  final List<_Value> values = [];
  late final List<String> dartNames = _valueNames(values.map((v) => v.name).toList());
  String get dart => _pascal(type);
}

String _camel(String snake) {
  final parts = snake.split('_');
  return parts.first + parts.skip(1).map(_capital).join();
}

String _pascal(String snake) => snake.split('_').map(_capital).join();

String _capital(String word) => word.isEmpty ? word : word[0].toUpperCase() + word.substring(1);

String _plural(String snake) {
  if (snake.endsWith('ss') || snake.endsWith('x') || snake.endsWith('ch') || snake.endsWith('sh')) return '${snake}es';
  if (snake.endsWith('s')) return snake;
  if (snake.endsWith('y') && !'aeiou'.contains(snake[snake.length - 2])) {
    return '${snake.substring(0, snake.length - 1)}ies';
  }
  return '${snake}s';
}

List<String> _valueNames(List<String> names) {
  var prefix = names.first.split('_');
  for (final name in names.skip(1)) {
    final words = name.split('_');
    var k = 0;
    while (k < prefix.length && k < words.length - 1 && prefix[k] == words[k]) {
      k++;
    }
    prefix = prefix.sublist(0, k);
  }
  if (names.length > 1 && prefix.isNotEmpty) {
    final stripped = [for (final n in names) _camel(n.split('_').skip(prefix.length).join('_'))];
    final usable = stripped.every(
      (n) => !_reserved.contains(n) && !_enumMembers.contains(n) && !n.startsWith(RegExp('[0-9]')),
    );
    if (usable) return stripped;
  }
  final whole = [for (final n in names) _camel(n)];
  for (final n in whole) {
    if (_reserved.contains(n) || _enumMembers.contains(n)) throw StateError('the enumeration value $n clashes');
  }
  return whole;
}

String _string(Pointer<Char> p) => p == nullptr ? '' : p.cast<Utf8>().toDartString();

String _docLine(String text, String indent) => text.isEmpty ? '' : '$indent/// ${_sentence(text)}\n';

String _sentence(String text) {
  final t = text.trim();
  final first = t.split(' ').first;
  final capital = first.contains('_') || first.toUpperCase() == first ? t : t[0].toUpperCase() + t.substring(1);
  return capital.endsWith('.') ? capital : '$capital.';
}

({List<_Table> tables, List<_Enum> enums}) _describe() {
  final tables = <_Table>[];
  final count = lwTableCount();
  for (var t = 0; t < count; t++) {
    final info = lwDescribe(t).ref;
    final fields = [
      for (var i = 0; i < info.fieldCount; i++)
        _Field(
          _string(info.fields[i].name),
          _string(info.fields[i].doc),
          info.fields[i].offset,
          info.fields[i].size,
          '${info.fields[i].type}',
          info.fields[i].refers,
          info.fields[i].values == nullptr ? null : _string(info.fields[i].values),
        ),
    ];
    tables.add(
      _Table(t, _string(info.table), _string(info.name), _string(info.doc), info.rowSize, '${info.layer}', fields),
    );
  }
  final enumTable = tables.firstWhere((t) => t.rowType == 'lw_enum_value');
  final offsets = {for (final f in enumTable.fields) f.name: f.offset};
  final rowCount = malloc<Uint32>();
  final rows = lwRows(nullptr, enumTable.index, rowCount).cast<Uint8>();
  final enums = <_Enum>[];
  for (var r = 0; r < rowCount.value; r++) {
    final row = rows + r * enumTable.rowSize;
    String text(String f) => _string((row + offsets[f]!).cast<Pointer<Char>>().value);
    int word(String f) => (row + offsets[f]!).cast<Uint32>().value;
    final type = text('type');
    if (enums.isEmpty || enums.last.type != type) enums.add(_Enum(type, word('is_flag') != 0));
    enums.last.values.add(_Value(text('name'), text('doc'), word('value')));
  }
  malloc.free(rowCount);
  final byName = {for (final e in enums) e.type: e};
  final layers = {for (final v in byName['lw_layer']!.values) v.value: v.name};
  final types = {for (final v in byName['lw_field_type']!.values) v.value: v.name};
  final resolved = [
    for (final t in tables)
      _Table(t.index, t.base, t.rowType, t.doc, t.rowSize, layers[int.parse(t.layer)]!, [
        for (final f in t.fields)
          _Field(f.name, f.doc, f.offset, f.size, types[int.parse(f.type)]!, f.refers, f.values),
      ]),
  ];
  _enumNames
    ..clear()
    ..addAll(enums.map((e) => e.dart));
  return (tables: resolved, enums: enums);
}

String generateTables() {
  if (sizeOf<IntPtr>() != _stableWord) throw UnsupportedError('generate on a platform with 8-byte pointers');
  final (:tables, :enums) = _describe();
  final byType = {for (final e in enums) e.type: e};
  final out = StringBuffer()
    ..writeln('// GENERATED by tool/gen_tables.dart from lw_describe and LW_T_ENUM. Do not edit.')
    ..writeln()
    ..writeln("part of '../labwright_rsrc.dart';")
    ..writeln()
    ..writeln('/// The ABI of the native library this binding was generated from.')
    ..writeln('const int lwAbiVersion = ${lwAbi()};')
    ..writeln();
  final rows = StringBuffer();
  final used = <String>{};
  for (final t in tables) {
    used.addAll(_writeTable(rows, t, tables, byType));
  }
  for (final MapEntry(key: scalar, value: (list, view, _, _)) in _lists.entries.where(
    (e) => used.contains(e.key) && e.key != 'u8',
  )) {
    out.writeln(
      '$list _${scalar}Of(Uint8List b) => b.buffer.$view(b.offsetInBytes, b.lengthInBytes ~/ $list.bytesPerElement);',
    );
  }
  out.writeln();
  for (final e in enums) {
    _writeEnum(out, e);
  }
  _writeTableEnum(out, tables, byType);
  _writeDocumentMixin(out, tables);
  _writeCatalogue(out, tables);
  _writeKeys(out, tables, 'type_code', 'code', 'LwTypeCodes', 'typeCodes');
  _writeKeys(out, tables, 'primitive', 'id', 'LwPrimitives', 'primitives');
  _writeKeys(out, tables, 'refnum_kind', 'code', 'LwRefnumKinds', 'refnumKinds');
  _writeKeys(out, tables, 'measure_flavour', 'code', 'LwMeasureFlavours', 'measureFlavours');
  _writeClassKeys(out, tables, _diagramHeap, 'LwDiagramClasses', 'diagram');
  _writeClassKeys(out, tables, _panelHeap, 'LwPanelClasses', 'panel');
  return '$out$rows';
}

void _writeEnum(StringBuffer out, _Enum e) {
  out.writeln('/// The values of `${e.type}`.');
  if (e.isFlag) {
    out.writeln('extension type const ${e.dart}(int bits) {');
    for (var i = 0; i < e.values.length; i++) {
      out
        ..write(_docLine(e.values[i].doc, '  '))
        ..writeln('  static const ${e.dartNames[i]} = ${e.dart}(${e.values[i].value});');
    }
    out
      ..writeln('  bool has(${e.dart} flag) => bits & flag.bits != 0;')
      ..writeln('  ${e.dart} operator |(${e.dart} other) => ${e.dart}(bits | other.bits);')
      ..writeln('}')
      ..writeln();
    return;
  }
  for (var i = 0; i < e.values.length; i++) {
    if (e.values[i].value != i) throw StateError('${e.type} is not numbered 0 to n-1');
  }
  out.writeln('enum ${e.dart} {');
  for (var i = 0; i < e.values.length; i++) {
    out
      ..write(_docLine(e.values[i].doc, '  '))
      ..writeln('  ${e.dartNames[i]}(${e.values[i].value})${i == e.values.length - 1 ? ';' : ','}');
  }
  out
    ..writeln('  const ${e.dart}(this.value);')
    ..writeln('  final int value;')
    ..writeln('  static ${e.dart} of(int value) => values[value];')
    ..writeln('}')
    ..writeln();
}

void _writeTableEnum(StringBuffer out, List<_Table> tables, Map<String, _Enum> byType) {
  final layer = byType['lw_layer']!;
  out.writeln('/// Every table of the library, in the order of its table numbers.');
  out.writeln('enum LwTable {');
  for (final t in tables) {
    final layerName = layer.dartNames[layer.values.indexWhere((v) => v.name == t.layer)];
    out
      ..write(_docLine(t.doc, '  '))
      ..writeln('  ${t.plural}(LwLayer.$layerName)${t == tables.last ? ';' : ','}');
  }
  out
    ..writeln('  const LwTable(this.layer);')
    ..writeln('  final LwLayer layer;')
    ..writeln('}')
    ..writeln();
}

void _writeDocumentMixin(StringBuffer out, List<_Table> tables) {
  out
    ..writeln('mixin _LwDocumentTables {')
    ..writeln('  T _view<T extends LwRows>(LwTable table, int rowSize, T Function(RsrcDocument, _Rows) make);');
  for (final t in tables.where((t) => !t.catalogue)) {
    out
      ..write(_docLine(t.doc, '  '))
      ..writeln(
        '  ${t.className} get ${t.plural} => _view(LwTable.${t.plural}, ${t.className}.rowSize, ${t.className}._);',
      );
  }
  out
    ..writeln('  /// The rows of [table], which is a stored or derived table.')
    ..writeln('  LwRows rowsOf(LwTable table) => switch (table) {');
  for (final t in tables.where((t) => !t.catalogue)) {
    out.writeln('    LwTable.${t.plural} => ${t.plural},');
  }
  out
    ..writeln("    _ => throw ArgumentError.value(table, 'table', 'a catalogue table; see LwCatalogue.rowsOf'),")
    ..writeln('  };')
    ..writeln('}')
    ..writeln();
}

void _writeCatalogue(StringBuffer out, List<_Table> tables) {
  out
    ..writeln('/// The catalogue tables: what the library knows without a file.')
    ..writeln('abstract final class LwCatalogue {');
  for (final t in tables.where((t) => t.catalogue)) {
    out
      ..write(_docLine(t.doc, '  '))
      ..writeln(
        '  static final ${t.className} ${t.plural} = '
        '${t.className}._(null, _rowsOf(nullptr, LwTable.${t.plural}, ${t.className}.rowSize));',
      );
  }
  out
    ..writeln('  /// The rows of [table], which is a catalogue table.')
    ..writeln('  static LwRows rowsOf(LwTable table) => switch (table) {');
  for (final t in tables.where((t) => t.catalogue)) {
    out.writeln('    LwTable.${t.plural} => ${t.plural},');
  }
  out
    ..writeln("    _ => throw ArgumentError.value(table, 'table', 'not a catalogue table'),")
    ..writeln('  };')
    ..writeln('  /// The row of a catalogue [table] whose key field equals [key].')
    ..writeln('  static int? find(LwTable table, int key) {')
    ..writeln('    final row = lwFind(nullptr, table.index, key);')
    ..writeln('    return row == lwNone ? null : row;')
    ..writeln('  }')
    ..writeln('}')
    ..writeln();
}

const _lists = {
  'u8': ('Uint8List', 'asUint8List', 'getUint8', 'setUint8'),
  'u16': ('Uint16List', 'asUint16List', 'getUint16', 'setUint16'),
  'u32': ('Uint32List', 'asUint32List', 'getUint32', 'setUint32'),
  'u64': ('Uint64List', 'asUint64List', 'getUint64', 'setUint64'),
  'i16': ('Int16List', 'asInt16List', 'getInt16', 'setInt16'),
  'i32': ('Int32List', 'asInt32List', 'getInt32', 'setInt32'),
  'i64': ('Int64List', 'asInt64List', 'getInt64', 'setInt64'),
  'f32': ('Float32List', 'asFloat32List', 'getFloat32', 'setFloat32'),
  'f64': ('Float64List', 'asFloat64List', 'getFloat64', 'setFloat64'),
};

String _scalar(_Field f) => switch (f.type) {
  'u8' || 'u16' || 'u32' || 'u64' || 'i16' || 'i32' || 'i64' || 'f32' || 'f64' => f.type,
  'fourcc' || 'row' || 'span' || 'undecoded' || 'text' || 'rows' => 'u32',
  'table' || 'table_id' => 'u16',
  'code' => 'u${f.size * _stableWord}',
  _ => throw StateError('no scalar for ${f.type}'),
};

int _scalarSize(String scalar) => int.parse(scalar.substring(1)) ~/ _stableWord;

final class _Layout {
  _Layout(this.table);
  final _Table table;
  final Set<String> lists = {};
  bool data = false;

  String offsetOf(_Field f, [int extra = 0]) {
    if (!table.catalogue) return '${f.offset + extra}';
    final pointers = table.fields.where((g) => g.type == 'cstr' && g.offset < f.offset).length;
    final fixed = f.offset + extra - pointers * _stableWord;
    return pointers == 0 ? '$fixed' : '$fixed + $pointers * _pointerSize';
  }

  String read(_Field f, [int extra = 0]) {
    final scalar = _scalar(f);
    final size = _scalarSize(scalar);
    final at = f.offset + extra;
    if (!table.catalogue && table.rowSize % size == 0 && at % size == 0) {
      lists.add(scalar);
      final stride = table.rowSize ~/ size;
      final slot = at ~/ size;
      return '_$scalar[i * $stride${slot == 0 ? '' : ' + $slot'}]';
    }
    data = true;
    final accessor = _lists[scalar]!.$3;
    final args = scalar == 'u8' ? '' : ', Endian.host';
    return '_data.$accessor(i * rowSize + ${offsetOf(f, extra)}$args)';
  }

  String write(_Field f, String value, [int extra = 0]) {
    final r = read(f, extra);
    if (r.startsWith('_data.')) {
      final scalar = _scalar(f);
      final args = scalar == 'u8' ? '' : ', Endian.host';
      return '_data.${_lists[scalar]!.$4}(i * rowSize + ${offsetOf(f, extra)}, $value$args)';
    }
    return '$r = $value';
  }
}

String _rowSizeExpr(_Table t) {
  if (!t.catalogue) return 'static const int rowSize = ${t.rowSize};';
  final pointers = t.fields.where((f) => f.type == 'cstr').length;
  if (pointers == 0) return 'static const int rowSize = ${t.rowSize};';
  return 'static final int rowSize = ${t.rowSize - pointers * _stableWord} + $pointers * _pointerSize;';
}

String _refDoc(_Field f, List<_Table> tables, Map<String, _Enum> byType) {
  final parts = <String>[];
  if ((f.type == 'row' || f.type == 'rows' || f.type == 'code') && f.refers < tables.length) {
    parts.add('${f.type == 'code' ? 'A key of' : 'Rows of'} [${tables[f.refers].className}].');
  }
  if (f.values != null) parts.add('Values: [${byType[f.values]!.dart}].');
  return parts.join(' ');
}

Set<String> _writeTable(StringBuffer out, _Table t, List<_Table> tables, Map<String, _Enum> byType) {
  final layout = _Layout(t);
  final names = <String>{};
  void claim(String name) {
    if (_tableMembers.contains(name) || !names.add(name) || _reserved.contains(name)) {
      throw StateError('${t.rowType}: the member $name clashes');
    }
  }

  final methods = StringBuffer();
  final handle = StringBuffer();
  final setters = StringBuffer();
  final generic = StringBuffer();
  for (var i = 0; i < t.fields.length; i++) {
    final f = t.fields[i];
    final own = f.values != null && f.doc.startsWith(f.values!) ? f.doc.substring(f.values!.length).trim() : f.doc;
    final doc = _docLine([own, _refDoc(f, tables, byType)].where((s) => s.isNotEmpty).join('. '), '  ');
    final referred = f.refers < tables.length ? tables[f.refers] : null;
    final e = f.values == null ? null : byType[f.values]!;
    final at = '_r.\$1.${f.dart}(_r.\$2)';
    switch (f.type) {
      case 'rows':
        final first = '${f.dart}First';
        final count = '${f.dart}Count';
        claim(first);
        claim(count);
        claim('${f.dart}At');
        methods
          ..write(doc)
          ..writeln('  int $first(int i) => ${layout.read(f)};')
          ..writeln('  int $count(int i) => ${layout.read(f, _scalarSize('u32'))};');
        handle
          ..write(doc)
          ..writeln('  int get $first => _r.\$1.$first(_r.\$2);')
          ..writeln('  int get $count => _r.\$1.$count(_r.\$2);')
          ..writeln(
            '  ${referred!.handleName} ${f.dart}At(int i) => _r.\$1.document!.${referred.plural}[$first + i];',
          );
        setters
          ..writeln('  void set${f.upper}First(int i, int value) => ${layout.write(f, 'value')};')
          ..writeln(
            '  void set${f.upper}Count(int i, int value) => ${layout.write(f, 'value', _scalarSize('u32'))};',
          );
        generic.writeln('      $i => ($first(i), $count(i)),');
      case 'span' || 'undecoded' || 'text':
        claim(f.dart);
        methods
          ..write(doc)
          ..writeln(
            '  LwSpan ${f.dart}(int i) => LwSpan(${layout.read(f)} << _wordBits | '
            '${layout.read(f, _scalarSize('u32'))});',
          );
        handle
          ..write(doc)
          ..writeln('  LwSpan get ${f.dart} => $at;');
        if (f.type == 'text') {
          claim('${f.dart}Text');
          handle.writeln('  String get ${f.dart}Text => _r.\$1.document!.text($at);');
        }
        setters.writeln(
          '  void set${f.upper}(int i, LwSpan value) { ${layout.write(f, 'value.at')}; '
          '${layout.write(f, 'value.len', _scalarSize('u32'))}; }',
        );
        generic.writeln('      $i => ${f.dart}(i),');
      case 'cstr':
        claim(f.dart);
        methods
          ..write(doc)
          ..writeln('  String ${f.dart}(int i) => _cstr(i * rowSize + ${layout.offsetOf(f)});');
        handle
          ..write(doc)
          ..writeln('  String get ${f.dart} => $at;');
        generic.writeln('      $i => ${f.dart}(i),');
      case 'table' || 'table_id':
        claim(f.dart);
        methods
          ..write(doc)
          ..writeln('  LwTable? ${f.dart}(int i) {')
          ..writeln('    final t = ${layout.read(f)};')
          ..writeln('    return t < LwTable.values.length ? LwTable.values[t] : null;')
          ..writeln('  }');
        handle
          ..write(doc)
          ..writeln('  LwTable? get ${f.dart} => $at;');
        setters.writeln(
          '  void set${f.upper}(int i, LwTable? value) => ${layout.write(f, 'value?.index ?? lwNoTable')};',
        );
        generic.writeln('      $i => ${layout.read(f)},');
      default:
        claim(f.dart);
        final dartType = f.type == 'f32' || f.type == 'f64' ? 'double' : 'int';
        methods
          ..write(doc)
          ..writeln('  $dartType ${f.dart}(int i) => ${layout.read(f)};');
        handle.write(doc);
        if (e != null) {
          handle.writeln(
            e.isFlag
                ? '  ${e.dart} get ${f.dart} => ${e.dart}($at);'
                : '  ${e.dart} get ${f.dart} => ${e.dart}.of($at);',
          );
        } else {
          handle.writeln('  $dartType get ${f.dart} => $at;');
        }
        if (f.type == 'row' && referred != null && !referred.catalogue) {
          claim('${f.dart}Row');
          handle
            ..writeln('  ${referred.handleName}? get ${f.dart}Row {')
            ..writeln('    final at = $at;')
            ..writeln('    return at == lwNone ? null : _r.\$1.document!.${referred.plural}[at];')
            ..writeln('  }');
        }
        setters.writeln('  void set${f.upper}(int i, $dartType value) => ${layout.write(f, 'value')};');
        generic.writeln('      $i => ${f.dart}(i),');
    }
  }
  out
    ..write(_docLine(t.doc, ''))
    ..writeln('final class ${t.className} extends LwRows {')
    ..writeln('  ${t.className}._(RsrcDocument? document, _Rows rows)')
    ..write('    : ');
  final inits = [
    for (final scalar in layout.lists) scalar == 'u8' ? '_u8 = rows.bytes' : '_$scalar = _${scalar}Of(rows.bytes)',
    if (layout.data) '_data = ByteData.sublistView(rows.bytes)',
    'super(document, rows.bytes, rows.bytes.lengthInBytes ~/ rowSize, rows.address)',
  ];
  out
    ..writeln('${inits.join(',\n      ')};')
    ..writeln('  ${_rowSizeExpr(t)}');
  for (final scalar in layout.lists) {
    out.writeln('  final ${_lists[scalar]!.$1} _$scalar;');
  }
  if (layout.data) out.writeln('  final ByteData _data;');
  out
    ..writeln('  @override')
    ..writeln('  LwTable get tableId => LwTable.${t.plural};')
    ..writeln('  @override')
    ..writeln("  List<String> get fieldNames => const [${t.fields.map((f) => "'${f.name}'").join(', ')}];")
    ..writeln('  ${t.handleName} operator [](int i) => ${t.handleName}._((this, i));')
    ..write(methods)
    ..writeln('  @override')
    ..writeln('  Object? field(int i, int f) => switch (f) {')
    ..write(generic)
    ..writeln('      _ => throw RangeError.range(f, 0, ${t.fields.length - 1}, \'f\'),')
    ..writeln('    };')
    ..writeln('}')
    ..writeln()
    ..write(_docLine('one row of [${t.className}]', ''))
    ..writeln('extension type const ${t.handleName}._((${t.className}, int) _r) {')
    ..writeln('  ${t.className} get rowTable => _r.\$1;')
    ..writeln('  int get rowIndex => _r.\$2;')
    ..write(handle)
    ..writeln('}')
    ..writeln();
  if (!t.stored) return layout.lists;
  out
    ..write(
      _docLine('rows of [${t.className}] in native memory the builder owns, to replace that table in an [LwEdit]', ''),
    )
    ..writeln('final class ${t.builderName} extends ${t.className} {')
    ..writeln(
      '  ${t.builderName}(int length) : super._(null, _builderRows(length * ${t.className}.rowSize));',
    )
    ..writeln('  factory ${t.builderName}.of(${t.className} rows, {int? length}) {')
    ..writeln('    final builder = ${t.builderName}(length ?? rows.length);')
    ..writeln(
      '    final n = builder.rowBytes.length < rows.rowBytes.length ? builder.rowBytes.length : rows.rowBytes.length;',
    )
    ..writeln('    builder.rowBytes.setRange(0, n, rows.rowBytes);')
    ..writeln('    return builder;')
    ..writeln('  }')
    ..write(setters)
    ..writeln('}')
    ..writeln();
  return layout.lists;
}

Future<String> formatted(String source) async {
  final process = await Process.start(Platform.resolvedExecutable, ['format', '--stdin-name=$output']);
  process.stdin.write(source);
  await process.stdin.close();
  final text = await process.stdout.transform(const SystemEncoding().decoder).join();
  final errors = await process.stderr.transform(const SystemEncoding().decoder).join();
  if (await process.exitCode != 0) throw StateError('dart format failed:\n$errors');
  return text;
}

Future<void> main() async {
  File(output).writeAsStringSync(await formatted(generateTables()));
  stdout.writeln('wrote $output');
}

List<({String name, int key})> _keyedNames(_Table table, String keyField) {
  final key = table.fields.firstWhere((f) => f.name == keyField);
  final name = table.fields.firstWhere((f) => f.name == 'name');
  final count = malloc<Uint32>();
  final rows = lwRows(nullptr, table.index, count).cast<Uint8>();
  final out = [
    for (var r = 0; r < count.value; r++)
      (
        name: _string((rows + r * table.rowSize + name.offset).cast<Pointer<Char>>().value),
        key: switch (key.size) {
          1 => (rows + r * table.rowSize + key.offset).value,
          2 => (rows + r * table.rowSize + key.offset).cast<Uint16>().value,
          _ => (rows + r * table.rowSize + key.offset).cast<Uint32>().value,
        },
      ),
  ];
  malloc.free(count);
  return out;
}

String _identifier(String text) {
  final words = text.split(RegExp('[^A-Za-z0-9]+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '';
  final joined = words.first[0].toLowerCase() + words.first.substring(1) + words.skip(1).map(_capital).join();
  return joined.startsWith(RegExp('[0-9]')) || _reserved.contains(joined) ? '' : joined;
}

const _diagramHeap = 0;
const _panelHeap = 1;

void _writeClassKeys(StringBuffer out, List<_Table> tables, int heap, String className, String heapName) {
  final t = tables.firstWhere((t) => t.base == 'class');
  Pointer<Uint8> field(Pointer<Uint8> rows, int r, String name) =>
      rows + r * t.rowSize + t.fields.firstWhere((f) => f.name == name).offset;
  final count = malloc<Uint32>();
  final rows = lwRows(nullptr, t.index, count).cast<Uint8>();
  final names = <String>{};
  out
    ..writeln('/// The codes of [LwCatalogue.classes] of the $heapName heap, as constants named after their `key`.')
    ..writeln('abstract final class $className {');
  for (var r = 0; r < count.value; r++) {
    if (field(rows, r, 'heap').cast<Uint16>().value != heap) continue;
    final key = _string(field(rows, r, 'key').cast<Pointer<Char>>().value);
    final id = _identifier(key);
    if (id.isEmpty) throw StateError('$className: the key $key names no constant');
    if (!names.add(id)) throw StateError('$className: two classes are named $id');
    out
      ..writeln('  /// ${_string(field(rows, r, 'name').cast<Pointer<Char>>().value)}')
      ..writeln('  static const int $id = ${field(rows, r, 'code').cast<Uint16>().value};');
  }
  malloc.free(count);
  out
    ..writeln('}')
    ..writeln();
}

void _writeKeys(StringBuffer out, List<_Table> tables, String table, String keyField, String className, String plural) {
  final t = tables.firstWhere((t) => t.base == table);
  final names = <String>{};
  out
    ..writeln('/// The keys of [LwCatalogue.$plural] that have a name, as constants named after it.')
    ..writeln('abstract final class $className {');
  for (final (:name, :key) in _keyedNames(t, keyField)) {
    final id = _identifier(name);
    if (id.isEmpty) continue;
    if (!names.add(id)) throw StateError('$className: two keys are named $id');
    out
      ..writeln('  /// $name')
      ..writeln('  static const int $id = $key;');
  }
  out
    ..writeln('}')
    ..writeln();
}
