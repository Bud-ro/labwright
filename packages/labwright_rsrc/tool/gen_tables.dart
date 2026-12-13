import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:labwright_rsrc/src/native.dart';

const output = 'lib/src/tables.g.dart';
const _bitsPerByte = 8;
const _reserved = {
  'assert', 'break', 'case', 'catch', 'class', 'const', 'continue', 'default', 'do', 'else', 'enum', 'extends', //
  'false', 'final', 'finally', 'for', 'if', 'in', 'is', 'new', 'null', 'rethrow', 'return', 'super', 'switch', //
  'this', 'throw', 'true', 'try', 'var', 'void', 'while', 'with',
};
const _signWords = {'+': 'plus', '-': 'minus'};
const _enumMembers = {'values', 'index', 'hashCode', 'runtimeType', 'toString', 'noSuchMethod', 'value', 'bits', 'has'};
final _enumNames = <String>{};
const _tableMembers = {
  'length',
  'rowBytes',
  'document',
  'tableId',
  'field',
  'rowSize',
  'rowTable',
  'rowIndex',
  'rows',
  'rowsBy',
};
const _renamed = {'field': 'field_index'};

final class _Field {
  _Field(
    this.name,
    this.doc,
    this.offset,
    this.size,
    this.type,
    this.keyPart,
    this.refers,
    this.values,
    this.flags,
    this.selector,
    this.cases,
  );
  final String name;
  final String doc;
  final int offset;
  final int size;
  final String type;
  final int keyPart;
  final int refers;
  final String? values;
  final int flags;
  final String? selector;
  final List<_Case> cases;
  bool get isKey => keyPart != 0;
  String get dart => _camel(_renamed[name] ?? name);
  String get upper => _pascal(_renamed[name] ?? name);
}

final class _Case {
  _Case(this.value, this.mask, this.type, this.refers);
  final int value;
  final int mask;
  final String type;
  final int refers;
}

const _unselected = {'section.body', 'deviation.row', 'extent.row', 'primitive_terminal.id'};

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
  bool isOpen = false;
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

String _escaped(String name) => _reserved.contains(name) || _enumMembers.contains(name) ? '$name\$' : name;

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
    final stripped = [
      for (final n in names) _escaped(_camel(n.split('_').skip(prefix.length).join('_'))),
    ];
    if (stripped.every((n) => !n.startsWith(RegExp('[0-9]')))) return stripped;
  }
  final whole = [for (final n in names) _camel(n)];
  for (final n in whole) {
    if (_reserved.contains(n) || _enumMembers.contains(n)) throw StateError('the enumeration value $n clashes');
  }
  return whole;
}

String _string(Pointer<Char> p) => p == nullptr ? '' : p.cast<Utf8>().toDartString();

final Uint8List _cataloguePool = () {
  final len = malloc<Size>();
  final pool = lwPool(nullptr, len);
  final bytes = pool == nullptr ? Uint8List(0) : Uint8List.fromList(pool.asTypedList(len.value));
  malloc.free(len);
  return bytes;
}();

String _spanText(Pointer<Uint8> at) {
  final words = at.cast<Uint32>();
  return utf8.decode(Uint8List.sublistView(_cataloguePool, words[0], words[0] + words[1]));
}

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
          info.fields[i].isKey,
          info.fields[i].refers,
          info.fields[i].values == nullptr ? null : _string(info.fields[i].values),
          info.fields[i].flags,
          info.fields[i].selector == nullptr ? null : _string(info.fields[i].selector),
          [
            for (var k = 0; k < info.fields[i].caseCount; k++)
              _Case(
                info.fields[i].cases[k].value,
                info.fields[i].cases[k].mask,
                '${info.fields[i].cases[k].type}',
                info.fields[i].cases[k].refers,
              ),
          ],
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
    String text(String f) => _spanText(row + offsets[f]!);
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
          _Field(
            f.name,
            f.doc,
            f.offset,
            f.size,
            types[int.parse(f.type)]!,
            f.keyPart,
            f.refers,
            f.values,
            f.flags,
            f.selector,
            [for (final c in f.cases) _Case(c.value, c.mask, types[int.parse(c.type)]!, c.refers)],
          ),
      ]),
  ];
  final open = byName['lw_field_flags']!.values.firstWhere((v) => v.name == 'field_open').value;
  for (final t in resolved) {
    for (final f in t.fields) {
      if (f.values != null && f.flags & open != 0) byName[f.values]!.isOpen = true;
    }
  }
  _idEnums
    ..clear()
    ..addAll({
      for (final t in resolved)
        if (t.catalogue && t.fields.any((f) => f.isKey && f.values == null)) t.base: _identifierEnums(t, byName),
    });
  _enumNames
    ..clear()
    ..addAll(enums.map((e) => e.dart))
    ..addAll(_idEnums.values.expand((e) => e).map((e) => e.dart));
  return (tables: resolved, enums: enums);
}

String generateTables() {
  final (:tables, :enums) = _describe();
  final byType = {for (final e in enums) e.type: e};
  final out = StringBuffer()
    ..writeln('// GENERATED by tool/gen_tables.dart from lw_describe and LW_T_ENUM. Do not edit.')
    ..writeln()
    ..writeln("part of '../labwright_rsrc.dart';")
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
    if (e.type == _sentinels) {
      _writeSentinels(out, e);
    } else {
      _writeEnum(out, e);
    }
  }
  _writeTableEnum(out, tables, byType);
  _writeDocumentMixin(out, tables);
  _writeCatalogue(out, tables);
  for (final e in _idEnums.values.expand((e) => e)) {
    _writeIdentifierEnum(out, e, byType);
  }
  return '$out$rows';
}

const _sentinels = 'lw_sentinel';

String _bitsMask(_Field f) => '0x${((1 << (f.size * _bitsPerByte)) - 1).toRadixString(_hex)}';

void _writeSentinels(StringBuffer out, _Enum e) {
  for (final v in e.values) {
    out
      ..write(_docLine(v.doc, ''))
      ..writeln('const int ${_camel('lw_${v.name}')} = 0x${v.value.toRadixString(_hex)};');
  }
  out.writeln();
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
    if (!e.isOpen && e.values[i].value != i) throw StateError('${e.type} is not numbered 0 to n-1');
  }
  out.writeln('enum ${e.dart} {');
  for (var i = 0; i < e.values.length; i++) {
    out
      ..write(_docLine(e.values[i].doc, '  '))
      ..writeln('  ${e.dartNames[i]}(${e.values[i].value})${i == e.values.length - 1 ? ';' : ','}');
  }
  out
    ..writeln('  const ${e.dart}(this.value);')
    ..writeln('  final int value;');
  if (e.isOpen) {
    out.writeln('  static ${e.dart}? of(int value) => switch (value) {');
    for (var i = 0; i < e.values.length; i++) {
      out.writeln('    ${e.values[i].value} => ${e.dartNames[i]},');
    }
    out
      ..writeln('    _ => null,')
      ..writeln('  };');
  } else {
    out.writeln('  static ${e.dart}? of(int value) => value >= 0 && value < values.length ? values[value] : null;');
  }
  out
    ..writeln('}')
    ..writeln();
}

void _writeTableEnum(StringBuffer out, List<_Table> tables, Map<String, _Enum> byType) {
  final layer = byType['lw_layer']!;
  out.writeln('/// Every table of the library, in the order of its table numbers.');
  out.writeln('enum LwTable {');
  for (final t in tables) {
    final layerName = layer.dartNames[layer.values.indexWhere((v) => v.name == t.layer)];
    out.writeln('  ${t.plural}(LwLayer.$layerName, ${t.rowSize})${t == tables.last ? ';' : ','}');
  }
  out
    ..writeln('  const LwTable(this.layer, this.rowSize);')
    ..writeln('  final LwLayer layer;')
    ..writeln('  final int rowSize;')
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
  'fourcc' || 'row' || 'span' || 'undecoded' || 'classed' || 'text' || 'rows' => 'u32',
  'table' || 'table_id' => 'u16',
  'code' || 'bool' => 'u${f.size * _bitsPerByte}',
  _ => throw StateError('no scalar for ${f.type}'),
};

int _scalarSize(String scalar) => int.parse(scalar.substring(1)) ~/ _bitsPerByte;

final class _Layout {
  _Layout(this.table);
  final _Table table;
  final Set<String> lists = {};
  bool data = false;

  String offsetOf(_Field f, [int extra = 0]) => '${f.offset + extra}';

  String read(_Field f, [int extra = 0]) {
    final scalar = _scalar(f);
    final size = _scalarSize(scalar);
    final at = f.offset + extra;
    if (table.rowSize % size == 0 && at % size == 0) {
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

const _everyBit = 0xffffffff;

String _holds(_Field selector, _Case c) => c.mask == _everyBit
    ? '_r.\$1.${selector.dart}(_r.\$2) == ${c.value}'
    : '(_r.\$1.${selector.dart}(_r.\$2) & ${c.mask}) == ${c.value}';

String _rowSizeExpr(_Table t) => 'static const int rowSize = ${t.rowSize};';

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
    final own = f.values == null ? f.doc : f.doc.replaceFirst(RegExp('^${f.values}:?'), '').trim();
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
        final iterable = !_reserved.contains(f.dart);
        if (iterable) claim(f.dart);
        methods
          ..writeln('  int $first(int i) => ${layout.read(f)};')
          ..writeln('  int $count(int i) => ${layout.read(f, _scalarSize('u32'))};');
        handle
          ..write(doc)
          ..writeln('  int get $first => _r.\$1.$first(_r.\$2);')
          ..writeln('  int get $count => _r.\$1.$count(_r.\$2);')
          ..writeln(
            '  ${referred!.handleName} ${f.dart}At(int i) => _r.\$1.document!.${referred.plural}[$first + i];',
          )
          ..write(
            iterable
                ? '  Iterable<${referred.handleName}> get ${f.dart} => Iterable.generate($count, ${f.dart}At);\n'
                : '',
          );
        setters
          ..writeln('  void set${f.upper}First(int i, int value) => ${layout.write(f, 'value')};')
          ..writeln(
            '  void set${f.upper}Count(int i, int value) => ${layout.write(f, 'value', _scalarSize('u32'))};',
          );
        generic.writeln('      $i => ($first(i), $count(i)),');
      case 'text' when t.catalogue:
        claim(f.dart);
        methods.writeln(
          '  String ${f.dart}(int i) => _catalogueText(${layout.read(f)}, '
          '${layout.read(f, _scalarSize('u32'))});',
        );
        handle
          ..write(doc)
          ..writeln('  String get ${f.dart} => $at;');
        generic.writeln('      $i => ${f.dart}(i),');
      case 'span' || 'undecoded' || 'classed' || 'text':
        claim(f.dart);
        methods.writeln(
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
      case 'bool':
        claim(f.dart);
        methods.writeln('  bool ${f.dart}(int i) => ${layout.read(f)} != 0;');
        handle
          ..write(doc)
          ..writeln('  bool get ${f.dart} => $at;');
        setters.writeln('  void set${f.upper}(int i, bool value) => ${layout.write(f, 'value ? 1 : 0')};');
        generic.writeln('      $i => ${f.dart}(i),');
      case 'table' || 'table_id':
        claim(f.dart);
        methods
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
        methods.writeln('  $dartType ${f.dart}(int i) => ${layout.read(f)};');
        handle.write(doc);
        final ids = referred == null ? null : _idEnums[referred.base];
        if (e == null && ids != null && ids.first.heap != null) {
          handle.writeln('  $dartType get ${f.dart} => $at;');
          final heap = t.fields.firstWhere((h) => h.name == f.selector);
          final heapEnum = byType[heap.values]!.dart;
          for (final id in ids) {
            claim('${id.heap}Class');
            handle.writeln(
              '  ${id.dart}? get ${id.heap}Class => '
              '_r.\$1.${heap.dart}(_r.\$2) == $heapEnum.${id.heap}.value ? ${id.dart}.of($at) : null;',
            );
          }
        } else if (e == null && ids != null) {
          handle.writeln('  ${ids.single.dart}? get ${f.dart} => ${ids.single.dart}.of($at);');
        } else if (e != null) {
          handle.writeln(
            e.isFlag
                ? '  ${e.dart} get ${f.dart} => ${e.dart}($at);'
                : e.isOpen
                ? '  ${e.dart}? get ${f.dart} => ${e.dart}.of($at${f.type.startsWith('i') ? ' & ${_bitsMask(f)}' : ''});'
                : '  ${e.dart} get ${f.dart} => ${e.dart}.values[$at${f.type.startsWith('i') ? ' & ${_bitsMask(f)}' : ''}];',
          );
        } else if (f.selector != null && f.cases.isNotEmpty && f.cases.every((c) => c.type == 'code')) {
          final sel = t.fields.firstWhere((h) => h.name == f.selector);
          final holds = [
            for (final c in f.cases) _holds(sel, c),
          ].join(' || ');
          handle.writeln('  $dartType? get ${f.dart} => $holds ? $at : null;');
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
  for (var i = 0; i < t.fields.length; i++) {
    final f = t.fields[i];
    if (f.selector == null || f.cases.isEmpty || f.cases.every((c) => c.type == 'code')) continue;
    if (_unselected.contains('${t.base}.${f.name}')) continue;
    final sel = t.fields.firstWhere((h) => h.name == f.selector);
    final selEnum = sel.values == null ? null : byType[sel.values];
    final byTable = <int, int>{};
    for (final c in f.cases) {
      if (c.refers < tables.length) byTable[c.refers] = (byTable[c.refers] ?? 0) + 1;
    }
    for (final (k, c) in f.cases.indexed) {
      final tag = selEnum?.values.indexWhere((v) => v.value == c.value);
      final byRow = c.type == 'row' || c.type == 'rows' || c.type == 'code';
      final suffix = byRow && c.refers < tables.length && byTable[c.refers] == 1
          ? _pascal(tables[c.refers].base)
          : tag != null && tag >= 0
          ? _pascal(selEnum!.dartNames[tag])
          : '$k';
      final name = suffix == f.upper ? '${f.dart}OrNull' : '${f.dart}$suffix';
      claim(name);
      final holds = _holds(sel, c);
      final raw = '_r.\$1.${f.dart}(_r.\$2)';
      final referred = c.refers < tables.length ? tables[c.refers] : null;
      switch (c.type) {
        case 'row' when referred != null && !referred.catalogue:
          handle
            ..writeln('  ${referred.handleName}? get $name {')
            ..writeln('    if (!($holds)) return null;')
            ..writeln('    final at = $raw;')
            ..writeln('    return at == lwNone ? null : _r.\$1.document!.${referred.plural}[at];')
            ..writeln('  }');
        case 'rows':
          handle.writeln('  (int, int)? get $name => $holds ? ($raw, _r.\$1.${t.fields[i + 1].dart}(_r.\$2)) : null;');
        case 'span' || 'text':
          handle.writeln(
            f.type == 'span' || f.type == 'text'
                ? '  LwSpan? get $name => $holds ? $raw : null;'
                : '  LwSpan? get $name => $holds ? LwSpan.of($raw, _r.\$1.${t.fields[i + 1].dart}(_r.\$2)) : null;',
          );
        default:
          handle.writeln('  int? get $name => $holds ? $raw : null;');
      }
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
    ..writeln('  Iterable<${t.handleName}> get rows => Iterable.generate(length, (i) => this[i]);')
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
  process.stdin.add(utf8.encode(source));
  await process.stdin.close();
  final (text, errors, code) = await (
    process.stdout.transform(utf8.decoder).join(),
    process.stderr.transform(utf8.decoder).join(),
    process.exitCode,
  ).wait;
  if (code != 0) throw StateError('dart format failed:\n$errors');
  return text;
}

Future<void> main() async {
  File(output).writeAsStringSync(await formatted(generateTables()));
  stdout.writeln('wrote $output');
}

final class _Member {
  _Member(this.name, this.doc, this.key, this.row, this.space);
  final String name;
  final String doc;
  final int key;
  final int row;
  final String? space;
}

final class _IdEnum {
  _IdEnum(this.dart, this.table, this.heap, this.members);
  final String dart;
  final _Table table;
  final String? heap;
  final List<_Member> members;
  int get firstRow => members.first.row;
  bool get contiguous => members.indexed.every((m) => m.$2.row == firstRow + m.$1);
}

const _heapField = 'heap';
const _spaceField = 'space';
const _keyName = 'key';
const _hashMark = '#';
const _hashWord = 'List';
const _idMembers = {'code', 'row', 'of', 'space', 'id'};
final _idEnums = <String, List<_IdEnum>>{};

String _fourccIdentifier(String text) => text.trim().toLowerCase().replaceAll(_hashMark, _hashWord);

int _intAt(Pointer<Uint8> at, int size) => switch (size) {
  1 => at.value,
  2 => at.cast<Uint16>().value,
  _ => at.cast<Uint32>().value,
};

List<_IdEnum> _identifierEnums(_Table t, Map<String, _Enum> byType) {
  final keys = t.fields.where((f) => f.isKey).toList();
  final key = keys.firstWhere((f) => f.keyPart == 1);
  final split = keys.where((f) => f.name == _heapField).firstOrNull;
  final space = keys.where((f) => f.name == _spaceField).firstOrNull;
  final nameField =
      t.fields.where((f) => f.name == _keyName).firstOrNull ?? t.fields.firstWhere((f) => f.name == 'name');
  final docField = t.fields.where((f) => f.name == 'doc').firstOrNull ?? t.fields.firstWhere((f) => f.name == 'name');
  final count = malloc<Uint32>();
  final rows = lwRows(nullptr, t.index, count).cast<Uint8>();
  final groups = <String?, List<_Member>>{};
  for (var r = 0; r < count.value; r++) {
    Pointer<Uint8> at(_Field f) => rows + r * t.rowSize + f.offset;
    final k = _intAt(at(key), key.size);
    final text = _spanText(at(nameField));
    if (text.isEmpty) continue;
    final name = key.type == 'fourcc' ? _fourccIdentifier(text) : _identifier(text);
    final heap = split == null ? null : _enumValueName(byType[split.values]!, _intAt(at(split), split.size));
    final spaceName = space == null ? null : _enumValueName(byType[space.values]!, _intAt(at(space), space.size));
    (groups[heap] ??= []).add(_Member(name, _spanText(at(docField)), k, r, spaceName));
  }
  malloc.free(count);
  return [
    for (final MapEntry(key: heap, value: members) in groups.entries)
      _IdEnum('Lw${heap == null ? _pascal(t.base) : '${_capital(heap)}Class'}', t, heap, _checked(t, members)),
  ];
}

List<_Member> _checked(_Table t, List<_Member> members) {
  final names = <String>{};
  return [
    for (final m in members)
      if (_enumMembers.contains(m.name) || _idMembers.contains(m.name))
        _named(names, _Member('${m.name}${_pascal(m.space ?? t.base)}', m.doc, m.key, m.row, m.space))
      else
        _named(names, m),
  ];
}

_Member _named(Set<String> names, _Member m) {
  if (!RegExp(r'^[a-z][A-Za-z0-9]*$').hasMatch(m.name) || _reserved.contains(m.name) || !names.add(m.name)) {
    throw StateError('the identifier ${m.name} of key ${m.key} clashes or is empty');
  }
  return m;
}

String _enumValueName(_Enum e, int value) => e.dartNames[e.values.indexWhere((v) => v.value == value)];

String _identifier(String text) {
  final signed = text.replaceAllMapped(RegExp(r'(?<![A-Za-z0-9])([+-])(?=[A-Za-z])'), (m) => ' ${_signWords[m[1]]} ');
  final words = signed.split(RegExp('[^A-Za-z0-9]+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '';
  final joined = words.first[0].toLowerCase() + words.first.substring(1) + words.skip(1).map(_capital).join();
  return joined.startsWith(RegExp('[0-9]')) || _reserved.contains(joined) ? '' : joined;
}

void _writeIdentifierEnum(StringBuffer out, _IdEnum e, Map<String, _Enum> byType) {
  final t = e.table;
  final spaced = e.members.first.space != null;
  final spaceEnum = spaced ? byType[t.fields.firstWhere((f) => f.name == _spaceField).values]!.dart : null;
  final spaceValues = spaced ? byType[t.fields.firstWhere((f) => f.name == _spaceField).values]! : null;
  int spaceValue(String name) => spaceValues!.values[spaceValues.dartNames.indexOf(name)].value;
  final shift = t.fields.firstWhere((f) => f.keyPart == 1).size * _bitsPerByte;
  int combined(_Member m) => spaced ? spaceValue(m.space!) << shift | m.key : m.key;
  out
    ..writeln(
      '/// The keys of [LwCatalogue.${t.plural}]${e.heap == null ? '' : ' of the ${e.heap} heap'}, '
      'each the row of that table it names.',
    )
    ..writeln('enum ${e.dart} {');
  for (var i = 0; i < e.members.length; i++) {
    final m = e.members[i];
    final args = spaced ? '$spaceEnum.${m.space}, ${m.key}' : _key(t, m.key);
    out
      ..write(_identifier(m.doc) == m.name ? '' : _docLine(m.doc, '  '))
      ..writeln('  ${m.name}($args)${i == e.members.length - 1 ? ';' : ','}');
  }
  out
    ..writeln(spaced ? '  const ${e.dart}(this.space, this.id);' : '  const ${e.dart}(this.code);')
    ..writeln(spaced ? '  final $spaceEnum space;\n  final int id;' : '  final int code;')
    ..writeln(
      e.contiguous
          ? '  ${t.handleName} get row => LwCatalogue.${t.plural}[index${e.firstRow == 0 ? '' : ' + ${e.firstRow}'}];'
          : '  ${t.handleName} get row => LwCatalogue.${t.plural}[_rows[index]];\n'
                '  static const List<int> _rows = [${e.members.map((m) => m.row).join(', ')}];',
    );
  final limit = e.members.map(combined).reduce((a, b) => a > b ? a : b) + 1;
  if (!spaced && limit <= _tableLimit) {
    final byCode = List.filled(limit, 'null');
    for (final m in e.members) {
      byCode[m.key] = m.name;
    }
    out
      ..writeln('  static ${e.dart}? of(int code) => code >= 0 && code < _byCode.length ? _byCode[code] : null;')
      ..writeln('  static const List<${e.dart}?> _byCode = [${byCode.join(', ')}];')
      ..writeln('}')
      ..writeln();
    return;
  }
  out.writeln(
    spaced
        ? '  static ${e.dart}? of($spaceEnum space, int id) => switch (space.value << $shift | id) {'
        : '  static ${e.dart}? of(int code) => switch (code) {',
  );
  for (final m in e.members) {
    out.writeln('    ${spaced ? combined(m) : _key(t, m.key)} => ${m.name},');
  }
  out
    ..writeln('    _ => null,')
    ..writeln('  };')
    ..writeln('}')
    ..writeln();
}

const _hex = 16;
const _tableLimit = 1 << 12;

String _key(_Table t, int key) =>
    t.fields.any((f) => f.isKey && f.type == 'fourcc') ? '0x${key.toRadixString(_hex)}' : '$key';
