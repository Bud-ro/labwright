import 'dart:convert';
import 'dart:io';

import 'package:labwright_rsrc/src/description_model.dart';

const output = 'lib/src/tables.g.dart';
const embedded = 'lib/src/description.g.dart';
const native = 'lib/src/native.dart';
const barrels = {'lib/labwright_rsrc.dart': 'hide', 'lib/edit.dart': 'show'};
const _editApi = ['LwDocumentEdit', 'LwEdit', 'LwCommit', 'LwCommitted', 'LwRefused', 'LwRefusal'];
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
  'rowSize',
  'find',
};
const _textTables = {'text', 'derived_text'};
const _oneRow = {'file', 'summary'};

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
    this.catalog,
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
  final String? catalog;
  bool get isKey => keyPart != 0;
  String get dart => _camel(name);
  String get upper => _pascal(name);
}

String _typeName(LwFieldType t) => t == LwFieldType.tableId ? 'table_id' : t.name;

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
  String get member => _camel(_oneRow.contains(base) ? base : _plural(base));
  bool get stored => layer == 'stored';
}

final class _CatalogField {
  _CatalogField(this.name, this.type);
  final String name;
  final Map<String, dynamic> type;
  String get kind => type['kind'] as String;
  String get dart => _escaped(_camel(name));
}

final class _List {
  _List(this.name, this.key, this.fields, this.rows);
  final String name;
  final List<String> key;
  final List<_CatalogField> fields;
  final List<Map<String, dynamic>> rows;
  String get member => _camel(name);
  String get singular => name.substring(0, name.length - (name.endsWith('sses') ? 2 : 1));
  String get className => 'Lw${_pascal(singular)}Info';
  _CatalogField field(String name) => fields.firstWhere((f) => f.name == name);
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

List<String> _valueNames(List<String> all) => [for (final n in all) _escaped(_camel(n))];

const _docWidth = 100;

final _cNames = <String, String>{};
final _snakeFields = <String>{};
const _cFunctions = {
  'lw_parse': '[LwDocument.parse]',
  'lw_parse_png': '[LwDocument.parsePng]',
  'lw_inner': '[LwDocument.inner]',
  'lw_emit': '[LwDocument.emit]',
  'lw_pool': '[LwDocument.pool]',
  'lw_rows': 'the table getters of [LwDocument]',
  'lw_find': '`find`',
  'lw_table_count': '[LwTable.values]',
  'lw_row_size': '[LwTable.rowSize]',
  'lw_free': '[LwDocument.dispose]',
  'lw_edit_begin': '[LwDocumentEdit.edit]',
  'lw_edit_bytes': '[LwEdit.addBytes]',
  'lw_edit_table': '[LwEdit.replace]',
  'lw_edit_commit': '[LwEdit.commit]',
  'lw_edit_abort': '[LwEdit.abort]',
  'lw_span': '[LwSpan]',
  'lw_refusal': '[LwRefusal]',
  'lw_table': '[LwTable]',
  'lw_fourcc': 'fourcc',
  'lw_float_bits': 'float bits',
  'lw_type_code_key': 'type code',
  'lw_class_code_key': 'class code',
};

void _nameCSpellings(List<_Table> tables, List<_Enum> enums) {
  _cNames.clear();
  _snakeFields.clear();
  for (final e in enums) {
    if (e.type == _sentinels) {
      for (final v in e.values) {
        _cNames['LW_${v.name.toUpperCase()}'] = '[${_camel('lw_${v.name}')}]';
      }
      continue;
    }
    _cNames[e.type] = '[${e.dart}]';
    final own = e.type.substring(_lwPrefix.length).toUpperCase();
    final prefix = 'LW_${e.isFlag ? own.substring(0, own.length - 1) : own}_';
    for (var i = 0; i < e.values.length; i++) {
      _cNames['$prefix${e.values[i].name.toUpperCase()}'] = '[${e.dart}.${e.dartNames[i]}]';
    }
  }
  for (final t in tables) {
    _cNames['LW_T_${t.base.toUpperCase()}'] = '[LwTable.${t.member}]';
    _cNames.putIfAbsent(t.rowType, () => '[${t.className}]');
    for (final f in t.fields) {
      final member = f.type == 'rows' ? '${f.dart}First' : f.dart;
      _cNames.putIfAbsent('${t.rowType}.${f.name}', () => '[${t.className}.$member]');
      if (f.name.contains('_')) _snakeFields.add(f.name);
    }
  }
}

final _cSpelling = RegExp(r'\b[A-Za-z_][A-Za-z0-9_]*(?:\.[a-z_][a-z0-9_]*)?\b');

String _dartSpelling(String text) => text.replaceAllMapped(_cSpelling, (m) {
  final word = m[0]!;
  if (_cFunctions[word] case final named?) return named;
  if (_cNames[word] case final named?) return named;
  final dot = word.indexOf('.');
  if (dot > 0) {
    final head = word.substring(0, dot);
    final named = _cFunctions[head] ?? _cNames[head];
    if (named == null) return word;
    final member = _camel(word.substring(dot + 1));
    return named.endsWith(']') ? '${named.substring(0, named.length - 1)}.$member]' : '$named.$member';
  }
  return _snakeFields.contains(word) ? _camel(word) : word;
});

final _angled = RegExp('<([A-Za-z][^<>]*)>');

String _docLine(String text, String indent) {
  if (text.trim().isEmpty) return '';
  final paragraphs = _dartSpelling(text.trim()).replaceAllMapped(_angled, (m) => '&lt;${m[1]}&gt;').split('\n\n');
  final first = paragraphs.first;
  final end = first.indexOf('. ');
  final summary = end < 0 ? first : first.substring(0, end + 1);
  final rest = [if (end >= 0) first.substring(end + 2), ...paragraphs.skip(1)];
  final out = StringBuffer(_wrapped(_sentence(summary), indent));
  for (final p in rest.where((p) => p.trim().isNotEmpty)) {
    out
      ..writeln('$indent///')
      ..write(_wrapped(_sentence(p), indent));
  }
  return out.toString();
}

String _wrapped(String text, String indent) {
  final out = StringBuffer();
  var line = '';
  for (final word in text.split(' ').where((w) => w.isNotEmpty)) {
    if (line.isNotEmpty && line.length + 1 + word.length > _docWidth) {
      out.writeln('$indent/// $line');
      line = word;
    } else {
      line = line.isEmpty ? word : '$line $word';
    }
  }
  if (line.isNotEmpty) out.writeln('$indent/// $line');
  return out.toString();
}

String _sentence(String text) {
  final t = text.trim();
  final first = t.split(' ').first;
  final capital = first.contains('_') || first.toUpperCase() == first ? t : t[0].toUpperCase() + t.substring(1);
  return capital.endsWith('.') ? capital : '$capital.';
}

const description = '../../native/rsrc/description/labwright_rsrc.json';
const catalogPath = '../../native/rsrc/description/labwright_rsrc_catalog.json';

List<_List> _catalogLists() => [
  for (final MapEntry(:key, :value)
      in ((jsonDecode(File(catalogPath).readAsStringSync()) as Map<String, dynamic>)['lists'] as Map<String, dynamic>)
          .entries)
    if (value case final Map<String, dynamic> l)
      _List(
        key,
        (l['key'] as List).cast<String>(),
        [
          for (final f in (l['fields'] as List).cast<Map<String, dynamic>>())
            _CatalogField(f['name'] as String, f['type'] as Map<String, dynamic>),
        ],
        (l['rows'] as List).cast<Map<String, dynamic>>(),
      ),
];

const _noTable = 0xffff;
const _open = 2, _sortedFlag = 4, _roleUnknownFlag = 8;

final _synthesized = <_Enum>[
  _Enum('lw_layer', false)
    ..values.addAll([
      _Value('stored', 'what the file says and nothing else can give; emit writes the file from these tables alone', 0),
      _Value('derived', 'what the stored tables mean, built by the reader when first asked for', 1),
    ]),
];

String _docOf(Map<String, dynamic> doc) => LwDescriptionModel.docText(doc);

({List<_Table> tables, List<_Enum> enums, List<_List> lists}) _describe() {
  final text = File(description).readAsStringSync();
  final model = LwDescriptionModel.parse(text);
  final json = model.json;
  final tables = [
    for (final t in model.tables)
      _Table(t.id, t.tableName, t.name, t.doc, t.rowSize, t.layerName, [
        for (final f in t.fields)
          _Field(
            f.name,
            f.doc,
            f.offset,
            f.size,
            _typeName(f.type),
            f.keyPart,
            f.refersId ?? _noTable,
            f.values,
            f.flags.bits,
            f.catalog,
          ),
      ]),
  ];
  final enumsJson = (json['enums'] as List).cast<Map<String, dynamic>>();
  final flagsJson = (json['flags'] as List).cast<Map<String, dynamic>>();
  final enums = <_Enum>[
    _Enum(_sentinels, false)
      ..values.addAll([
        for (final c in (json['constants'] as List).cast<Map<String, dynamic>>())
          if (c['c_name'] == 'LW_NONE' || (c['c_name'] as String).startsWith('LW_NO_'))
            _Value(
              (c['c_name'] as String).substring('LW_'.length).toLowerCase(),
              _docOf(c['doc'] as Map<String, dynamic>),
              c['value'] as int,
            ),
      ]),
  ];
  final declared = {
    for (final e in enumsJson)
      if (e['c_name'] != 'lw_table')
        e['name'] as String: _Enum(e['c_name'] as String, false)
          ..isOpen = e['open'] == true
          ..values.addAll([
            for (final v in (e['values'] as List).cast<Map<String, dynamic>>())
              _Value(v['name'] as String, _withMark(v), (v['value'] as int).toUnsigned(32)),
          ]),
    for (final e in flagsJson)
      e['name'] as String: _Enum(e['c_name'] as String, true)
        ..values.addAll([
          for (final v in (e['bits'] as List).cast<Map<String, dynamic>>())
            _Value(v['name'] as String, _withMark(v), v['mask'] as int),
        ]),
  };
  for (final o in (json['order'] as List).cast<Map<String, dynamic>>()) {
    if (declared[o['name']] case final e?) enums.add(e);
  }
  enums.addAll(_synthesized);
  final byName = {for (final e in enums) e.type: e};
  for (final t in tables) {
    for (final f in t.fields) {
      if (f.values != null && f.flags & _open != 0) byName[f.values]!.isOpen = true;
    }
  }
  _sorted = _sortedFlag;
  _roleUnknown = _roleUnknownFlag;
  final lists = _catalogLists();
  _idEnums
    ..clear()
    ..addAll({
      for (final l in lists)
        if (l.key.isNotEmpty) l.name: _identifierEnums(l, byName),
    });
  _nameCSpellings(tables, enums);
  _enumNames
    ..clear()
    ..addAll(enums.map((e) => e.dart))
    ..addAll(_idEnums.values.expand((e) => e).map((e) => e.dart));
  return (tables: tables, enums: enums, lists: lists);
}

String generateTables() {
  final (:tables, :enums, :lists) = _describe();
  final byType = {for (final e in enums) e.type: e};
  final out = StringBuffer()
    ..writeln('// GENERATED by tool/gen_tables.dart from native/rsrc/description. Do not edit.')
    ..writeln()
    ..writeln("part of 'rsrc.dart';")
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
  _writeCatalog(out, lists, tables, byType);
  for (final e in _idEnums.values.expand((e) => e)) {
    _writeIdentifierEnum(out, e, byType);
  }
  return '$out$rows';
}

const _sentinels = 'lw_sentinel';
const _lwPrefix = 'lw_';
var _sorted = 0;
var _roleUnknown = 0;
const _padding = 'reserved';
String _find(_Table t, Map<String, _Enum> byType) {
  final parts = t.fields.where((f) => f.isKey).toList()..sort((a, b) => a.keyPart - b.keyPart);
  if (parts.isEmpty) return '';
  final params = <String>[], packed = <String>[];
  var shift = 0;
  for (final f in parts) {
    final span = f.type == 'span' || f.type == 'text', e = f.values == null ? null : byType[f.values]!.dart;
    params.add('${span ? 'LwSpan' : e ?? 'int'} ${f.dart}');
    final read = span ? '.bits' : (e == null ? ' & ${_bitsMask(f)}' : '.value');
    packed.add('(${f.dart}$read) << $shift');
    shift += f.size * _bitsPerByte;
  }
  final list = parts.length == 1 ? params.single : '{${params.map((p) => 'required $p').join(', ')}}';
  return '  /// The row of this key, or [lwNone].\n  int find($list) => _find(${packed.join(' | ')});\n';
}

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
    out.writeln('  ${t.member}(LwLayer.$layerName, ${t.rowSize})${t == tables.last ? ';' : ','}');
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
    ..writeln('  T _table<T extends LwRows>(LwTable table, int rowSize, T Function(LwDocument, _Rows) make);');
  for (final t in tables) {
    out
      ..write(_docLine(t.doc, '  '))
      ..writeln(
        '  ${t.className} get ${t.member} => _table(LwTable.${t.member}, ${t.className}.rowSize, ${t.className}._);',
      );
  }
  out
    ..writeln('  /// The rows of [table].')
    ..writeln('  LwRows rowsOf(LwTable table) => switch (table) {');
  for (final t in tables) {
    out.writeln('    LwTable.${t.member} => ${t.member},');
  }
  out
    ..writeln('  };')
    ..writeln('}')
    ..writeln();
}

void _writeCatalog(StringBuffer out, List<_List> lists, List<_Table> tables, Map<String, _Enum> byType) {
  final named = <String>{};
  String read(_CatalogField f) {
    final at = "r['${f.name}']";
    switch (f.kind) {
      case 'text':
        return '$at! as String';
      case 'bool':
        return '$at! as bool';
      case 'array':
        return 'List<int>.unmodifiable($at! as List<Object?>)';
      case 'enum' || 'table':
        final c = f.kind == 'table' ? 'lw_table' : f.type['c_type'] as String;
        named.add(c);
        return '${_namedValues(c)}[$at]!';
      default:
        return '$at! as int';
    }
  }

  String dartType(_CatalogField f) => switch (f.kind) {
    'text' => 'String',
    'bool' => 'bool',
    'array' => 'List<int>',
    'table' => 'LwTable',
    'enum' => byType[f.type['c_type']]!.dart,
    _ => 'int',
  };
  for (final l in lists) {
    out
      ..writeln('/// A row of [LwCatalog.${l.member}].')
      ..writeln('final class ${l.className} {')
      ..writeln('  ${l.className}._(Map<String, Object?> r)')
      ..writeln('    : ${[for (final f in l.fields) '${f.dart} = ${read(f)}'].join(',\n      ')};');
    for (final f in l.fields) {
      out.writeln('  final ${dartType(f)} ${f.dart};');
    }
    out
      ..writeln('}')
      ..writeln();
  }
  for (final c in named) {
    final values = c == 'lw_table'
        ? [for (final t in tables) "'${t.base}': LwTable.${t.member}"]
        : [
            for (final (i, v) in byType[c]!.values.indexed)
              "'${v.name}': ${byType[c]!.dart}.${byType[c]!.dartNames[i]}",
          ];
    out
      ..writeln('const Map<String, ${c == 'lw_table' ? 'LwTable' : byType[c]!.dart}> ${_namedValues(c)} = {')
      ..writeln('  ${values.join(',\n  ')},')
      ..writeln('};')
      ..writeln();
  }
  out
    ..writeln('/// What the library knows without a file, read from the catalog file the build tool writes, which the')
    ..writeln('/// package embeds; parsed on first use.')
    ..writeln('abstract final class LwCatalog {')
    ..writeln(
      "  static final Map<String, Object?> _lists = (jsonDecode(lwCatalogText) as Map<String, Object?>)['lists']! as Map<String, Object?>;",
    )
    ..write(
      _docLine(
        'The rows of the catalog list [list], each field by name: a number, a text, a boolean, a list of numbers or the '
            'name of a value of an enumeration',
        '  ',
      ),
    )
    ..writeln(
      "  static List<Map<String, Object?>> rowsOf(String list) => ((_lists[list]! as Map<String, Object?>)['rows']! as List<Object?>).cast();",
    )
    ..write(_docLine('The fields of the catalog list [list] that together name one of its rows, part 1 first', '  '))
    ..writeln(
      "  static List<String> keyOf(String list) => ((_lists[list]! as Map<String, Object?>)['key']! as List<Object?>).cast();",
    );
  for (final l in lists) {
    out
      ..writeln('  /// The rows of the catalog list `${l.name}`.')
      ..writeln(
        "  static final List<${l.className}> ${l.member} = List.unmodifiable(rowsOf('${l.name}').map(${l.className}._));",
      );
  }
  out
    ..write(
      _docLine(
        'The row of the catalog list [list] whose key is [key], [next] its second part where it has two, each field '
            'by name; or null',
        '  ',
      ),
    )
    ..writeln('  static Map<String, Object?>? find(String list, int key, [int next = 0]) {')
    ..writeln('    final i = switch (list) {');
  for (final l in lists.where((l) => l.key.isNotEmpty)) {
    final parts = [
      for (final (i, k) in l.key.indexed)
        switch (l.field(k).kind) {
          'enum' => 'r.${l.field(k).dart}.value == ${i == 0 ? 'key' : 'next'}',
          _ => 'r.${l.field(k).dart} == ${i == 0 ? 'key' : 'next'}',
        },
    ];
    out.writeln("      '${l.name}' => ${l.member}.indexWhere((r) => ${parts.join(' && ')}),");
  }
  out
    ..writeln('      _ => -1,')
    ..writeln('    };')
    ..writeln('    return i < 0 ? null : rowsOf(list)[i];')
    ..writeln('  }')
    ..writeln('}')
    ..writeln();
}

String _namedValues(String cName) => '_${_camel(cName.substring(_lwPrefix.length))}Named';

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

String _rowSizeExpr(_Table t) => 'static const int rowSize = ${t.rowSize};';

String _refDoc(_Field f, List<_Table> tables, Map<String, _Enum> byType) {
  final parts = <String>[];
  if ((f.type == 'row' || f.type == 'rows') && f.refers < tables.length) {
    parts.add('Rows of [${tables[f.refers].className}].');
  }
  if (f.catalog case final list?) parts.add('A key of [LwCatalog.${_camel(list)}].');
  if (f.values != null) parts.add('Values: [${byType[f.values]!.dart}].');
  return parts.join(' ');
}

Set<String> _writeTable(StringBuffer out, _Table t, List<_Table> tables, Map<String, _Enum> byType) {
  final layout = _Layout(t);
  final names = <String>{};
  void claimShown(String name) {
    if (_tableMembers.contains(name) || !names.add(name) || _reserved.contains(name)) {
      throw StateError('${t.rowType}: the member $name clashes');
    }
  }

  final shown = StringBuffer();
  final setters = StringBuffer();
  for (final f in t.fields) {
    final hidden = f.flags & _roleUnknown != 0 || f.name.contains(_padding);
    if (hidden && !t.stored) continue;
    final methods = hidden ? StringBuffer() : shown;
    void claim(String name) {
      if (!hidden) claimShown(name);
    }

    final own = f.values == null ? f.doc : f.doc.replaceFirst(RegExp('^${f.values}(:|\$)'), '').trim();
    methods.write(_docLine([own, _refDoc(f, tables, byType)].where((s) => s.isNotEmpty).join('. '), '  '));
    final e = f.values == null ? null : byType[f.values]!;
    switch (f.type) {
      case 'rows':
        final first = '${f.dart}First';
        final count = '${f.dart}Count';
        claim(first);
        claim(count);
        methods
          ..writeln('  int $first(int i) => ${layout.read(f)};')
          ..writeln('  int $count(int i) => ${layout.read(f, _scalarSize('u32'))};');
        if (_textTables.contains(tables[f.refers].base)) {
          claim(f.dart);
          methods
            ..write(_docLine('The texts [$first] and [$count] name, as [LwDocument.text] reads them.', '  '))
            ..writeln(
              '  List<String> ${f.dart}(int i) => _texts(LwTable.${tables[f.refers].member}, $first(i), $count(i));',
            );
        }
        setters
          ..write(_docLine('Sets the first row of the run `${f.dart}` in row [i]', '  '))
          ..writeln('  void set${f.upper}First(int i, int value) => ${layout.write(f, 'value')};')
          ..write(_docLine('Sets the count of the run `${f.dart}` in row [i]', '  '))
          ..writeln(
            '  void set${f.upper}Count(int i, int value) => ${layout.write(f, 'value', _scalarSize('u32'))};',
          );
      case 'span' || 'undecoded' || 'classed' || 'text':
        claim(f.dart);
        methods.writeln(
          '  LwSpan ${f.dart}(int i) => LwSpan(${layout.read(f)} << _wordBits | '
          '${layout.read(f, _scalarSize('u32'))});',
        );
        setters.write(_docLine('Sets `${f.dart}` in row [i]', '  '));
        setters.writeln(
          '  void set${f.upper}(int i, LwSpan value) { ${layout.write(f, 'value.at')}; '
          '${layout.write(f, 'value.len', _scalarSize('u32'))}; }',
        );
      case 'bool':
        claim(f.dart);
        methods.writeln('  bool ${f.dart}(int i) => ${layout.read(f)} != 0;');
        setters.write(_docLine('Sets `${f.dart}` in row [i]', '  '));
        setters.writeln('  void set${f.upper}(int i, bool value) => ${layout.write(f, 'value ? 1 : 0')};');
      case 'table' || 'table_id':
        claim(f.dart);
        methods
          ..writeln('  LwTable? ${f.dart}(int i) {')
          ..writeln('    final t = ${layout.read(f)};')
          ..writeln('    return t < LwTable.values.length ? LwTable.values[t] : null;')
          ..writeln('  }');
        setters.write(_docLine('Sets `${f.dart}` in row [i]', '  '));
        setters.writeln(
          '  void set${f.upper}(int i, LwTable? value) => ${layout.write(f, 'value?.index ?? lwNoTable')};',
        );
      default:
        claim(f.dart);
        final dartType = f.type == 'f32' || f.type == 'f64' ? 'double' : 'int';
        final raw = layout.read(f);
        final masked = f.type.startsWith('i') ? '$raw & ${_bitsMask(f)}' : raw;
        methods.writeln(switch (e) {
          null => '  $dartType ${f.dart}(int i) => $raw;',
          _Enum(isFlag: true) => '  ${e.dart} ${f.dart}(int i) => ${e.dart}($raw);',
          _Enum(isOpen: true) => '  ${e.dart}? ${f.dart}(int i) => ${e.dart}.of($masked);',
          _ => '  ${e.dart} ${f.dart}(int i) => ${e.dart}.values[$masked];',
        });
        if (f.flags & _sorted != 0) {
          methods
            ..write(_docLine('The rows whose [${f.dart}] is [value], found by bisection: the rows ascend by it', '  '))
            ..writeln('  ({int first, int count}) rowsBy${f.upper}(int value) => _rowsBy(${f.dart}, value);');
        }
        setters.write(_docLine('Sets `${f.dart}` in row [i]', '  '));
        setters.writeln(
          '  void set${f.upper}(int i, $dartType value) => ${layout.write(f, 'value')};',
        );
    }
  }
  out
    ..write(_docLine(t.doc, ''))
    ..writeln('final class ${t.className} extends LwRows {')
    ..writeln('  ${t.className}._(LwDocument? document, _Rows rows)')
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
    ..writeln('  LwTable get tableId => LwTable.${t.member};')
    ..write(shown)
    ..write(_find(t, byType))
    ..writeln('}')
    ..writeln();
  if (!t.stored) return layout.lists;
  out
    ..write(
      _docLine(
        'rows of [${t.className}] in native memory the builder owns, to replace that table in an [LwEdit]. A builder '
            'sets every field, those the rows do not read among them: fields whose role is not known and reserved '
            'fields. A builder belongs to no document, so its text helpers, which read the texts of a document, throw',
        '',
      ),
    )
    ..writeln('final class ${t.builderName} extends ${t.className} {')
    ..write(_docLine('A builder of [length] rows whose every byte is zero', '  '))
    ..writeln(
      '  ${t.builderName}(int length) : super._(null, _builderRows(length * ${t.className}.rowSize));',
    )
    ..write(
      _docLine(
        'A builder that holds a copy of [rows], cut to [length] rows or padded with zero rows to it; [length] '
            'defaults to the length of [rows]',
        '  ',
      ),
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

const _barrelDocs = {
  'hide':
      '/// Reads RSRC files: parse a file into an [LwDocument], read its tables in place, and write it back with\n'
      '/// [LwDocument.emit]. Editing lives in `package:labwright_rsrc/edit.dart`.\n',
  'show':
      '/// Edits RSRC files: [LwDocumentEdit.edit] starts an [LwEdit], builders such as [LwRecordBuilder] make new\n'
      '/// rows for a stored table, and [LwEdit.commit] makes the new document. Import it beside\n'
      '/// `package:labwright_rsrc/labwright_rsrc.dart`.\n',
};

String generateBarrel(String combinator) {
  final names = [..._editApi, for (final t in _describe().tables.where((t) => t.stored)) t.builderName];
  return "// GENERATED by tool/gen_tables.dart from native/rsrc/description/labwright_rsrc.json. Do not edit.\n\n${_barrelDocs[combinator]}library;\n\n"
      "export 'src/rsrc.dart' $combinator ${names.join(', ')};\n";
}

String _literalLines(String json) => [
  for (final line in json.split('\n'))
    if (line.trim() case final t when t.isNotEmpty)
      "  '${t.replaceAll('\\', '\\\\').replaceAll("'", "\\'").replaceAll(r'$', r'\$')}'",
].join('\n');

String generateEmbedded() =>
    '// GENERATED by tool/gen_tables.dart from native/rsrc/description. Do not edit.\n\n'
    'const String lwDescriptionText =\n${_literalLines(File(description).readAsStringSync())};\n\n'
    'const String lwCatalogText =\n${_literalLines(File(catalogPath).readAsStringSync())};\n';

const _leafFunctions = {'lw_pool', 'lw_edit_table', 'lw_row_size', 'lw_table_count'};

String generateNative() {
  final json = LwDescriptionModel.parse(File(description).readAsStringSync()).json;
  List<Map<String, dynamic>> listed(String key) => (json[key] as List).cast<Map<String, dynamic>>();
  final backing = {for (final e in listed('enums')) e['c_name'] as String: e['backing'] as Map<String, dynamic>};
  final structs = {for (final s in listed('structs')) s['c_name'] as String: s};
  final passed = <String>{};
  String nativeType(Map<String, dynamic> t) => switch (t['kind']) {
    'void' || 'rows' => 'Void',
    'int' when t['c_type'] == 'size_t' => 'Size',
    'int' || 'reserved' => '${t['signed'] == true ? 'Int' : 'Uint'}${t['bits']}',
    'enum' || 'table' => nativeType(backing[t['c_type']]!),
    'handle' => 'Lw${t['name']}Handle',
    'struct' => 'Lw${structs[(passed..add(t['c_type'] as String)).last]!['name']}Struct',
    'pointer' => 'Pointer<${nativeType(t['to'] as Map<String, dynamic>)}>',
    final kind => throw StateError('no FFI type for a $kind'),
  };
  String dartType(String native) => switch (native) {
    'Void' => 'void',
    _ when native.startsWith('Pointer') => native,
    _ => 'int',
  };
  final functions = StringBuffer();
  for (final f in listed('functions')) {
    final name = f['c_name'] as String;
    final params = [
      for (final p in (f['params'] as List).cast<Map<String, dynamic>>())
        (name: _camel(p['name'] as String), type: nativeType(p['type'] as Map<String, dynamic>)),
    ];
    final returns = nativeType(f['returns'] as Map<String, dynamic>);
    functions
      ..writeln(
        '@Native<$returns Function(${params.map((p) => p.type).join(', ')})>'
        "(symbol: '$name'${_leafFunctions.contains(name) ? ', isLeaf: true' : ''})",
      )
      ..writeln(
        'external ${dartType(returns)} ${_camel(name)}(${params.map((p) => '${dartType(p.type)} ${p.name}').join(', ')});',
      )
      ..writeln();
  }
  final out = StringBuffer()
    ..writeln('// GENERATED by tool/gen_tables.dart from native/rsrc/description/labwright_rsrc.json. Do not edit.')
    ..writeln()
    ..writeln("@DefaultAsset('package:labwright_rsrc/labwright_rsrc')")
    ..writeln('library;')
    ..writeln()
    ..writeln("import 'dart:ffi';")
    ..writeln();
  for (final h in listed('handles')) {
    out
      ..writeln('final class Lw${h['name']}Handle extends Opaque {}')
      ..writeln();
  }
  for (final s in structs.values.where((s) => passed.contains(s['c_name']))) {
    out.writeln('final class Lw${s['name']}Struct extends Struct {');
    for (final field in (s['fields'] as List).cast<Map<String, dynamic>>()) {
      out
        ..writeln('  @${nativeType(field['type'] as Map<String, dynamic>)}()')
        ..writeln('  external int ${_camel(field['name'] as String)};');
    }
    out
      ..writeln('}')
      ..writeln();
  }
  return '$out$functions';
}

Future<void> main() async {
  File(output).writeAsStringSync(await formatted(generateTables()));
  File(embedded).writeAsStringSync(await formatted(generateEmbedded()));
  File(native).writeAsStringSync(await formatted(generateNative()));
  for (final MapEntry(key: path, value: combinator) in barrels.entries) {
    File(path).writeAsStringSync(await formatted(generateBarrel(combinator)));
  }
  stdout.writeln('wrote $output, $embedded, $native and ${barrels.keys.join(', ')}');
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
  _IdEnum(this.dart, this.list, this.heap, this.members);
  final String dart;
  final _List list;
  final String? heap;
  final List<_Member> members;
  int get firstRow => members.first.row;
  bool get contiguous => members.indexed.every((m) => m.$2.row == firstRow + m.$1);
}

const _heapField = 'heap';
const _spaceField = 'id_space';
const _keyName = 'key';
const _hashMark = '#';
const _hashWord = 'List';
const _idMembers = {'code', 'row', 'of', 'space', 'id'};
final _idEnums = <String, List<_IdEnum>>{};

String _fourccIdentifier(String text) => text.trim().toLowerCase().replaceAll(_hashMark, _hashWord);

List<_IdEnum> _identifierEnums(_List l, Map<String, _Enum> byType) {
  final key = l.field(l.key.first);
  final split = l.key.contains(_heapField) ? l.field(_heapField) : null;
  final space = l.key.contains(_spaceField) ? l.field(_spaceField) : null;
  final nameField = l.fields.where((f) => f.name == _keyName).firstOrNull ?? l.field('name');
  final docField = l.fields.where((f) => f.name == 'doc').firstOrNull ?? l.field('name');
  final groups = <String?, List<_Member>>{};
  String valueName(_CatalogField f, Object? v) {
    final e = byType[f.type['c_type']]!;
    return _enumValueName(e, e.values.firstWhere((x) => x.name == v).value);
  }

  for (final (r, row) in l.rows.indexed) {
    final k = row[key.name] as int;
    final text = row[nameField.name] as String;
    if (text.isEmpty) continue;
    final name = key.kind == 'fourcc' ? _fourccIdentifier(text) : _identifier(text);
    final heap = split == null ? null : valueName(split, row[split.name]);
    final spaceName = space == null ? null : valueName(space, row[space.name]);
    (groups[heap] ??= []).add(_Member(name, row[docField.name] as String, k, r, spaceName));
  }
  return [
    for (final MapEntry(key: heap, value: members) in groups.entries)
      _IdEnum('Lw${heap == null ? _pascal(l.singular) : '${_capital(heap)}Class'}', l, heap, _checked(l, members)),
  ];
}

List<_Member> _checked(_List l, List<_Member> members) {
  final names = <String>{};
  return [
    for (final m in members)
      if (_enumMembers.contains(m.name) || _idMembers.contains(m.name))
        _named(names, _Member('${m.name}${_pascal(m.space ?? l.singular)}', m.doc, m.key, m.row, m.space))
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
  final l = e.list;
  final spaced = e.members.first.space != null;
  final spaceValues = spaced ? byType[l.field(_spaceField).type['c_type']]! : null;
  final spaceEnum = spaceValues?.dart;
  int spaceValue(String name) => spaceValues!.values[spaceValues.dartNames.indexOf(name)].value;
  final shift = spaced ? l.field(l.key.first).type['bits'] as int : 0;
  int combined(_Member m) => spaced ? spaceValue(m.space!) << shift | m.key : m.key;
  out
    ..writeln(
      '/// The keys of [LwCatalog.${l.member}]${e.heap == null ? '' : ' of the ${e.heap} heap'}, '
      'each the row of that list it names.',
    )
    ..writeln('enum ${e.dart} {');
  for (var i = 0; i < e.members.length; i++) {
    final m = e.members[i];
    final args = spaced ? '$spaceEnum.${m.space}, ${m.key}' : _key(l, m.key);
    out
      ..write(_identifier(m.doc) == m.name ? '' : _docLine(m.doc, '  '))
      ..writeln('  ${m.name}($args)${i == e.members.length - 1 ? ';' : ','}');
  }
  out
    ..writeln(spaced ? '  const ${e.dart}(this.space, this.value);' : '  const ${e.dart}(this.value);')
    ..writeln(spaced ? '  final $spaceEnum space;\n  final int value;' : '  final int value;')
    ..writeln(
      e.contiguous
          ? '  int get row => index${e.firstRow == 0 ? '' : ' + ${e.firstRow}'};'
          : '  int get row => _rows[index];\n'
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
    out.writeln('    ${spaced ? combined(m) : _key(l, m.key)} => ${m.name},');
  }
  out
    ..writeln('    _ => null,')
    ..writeln('  };')
    ..writeln('}')
    ..writeln();
}

const _hex = 16;
const _tableLimit = 1 << 12;

String _key(_List l, int key) => l.field(l.key.first).kind == 'fourcc' ? '0x${key.toRadixString(_hex)}' : '$key';

String _withMark(Map<String, dynamic> v) {
  final doc = _docOf(v['doc'] as Map<String, dynamic>);
  return [if (doc.isNotEmpty) doc, if (v['role_unknown'] == true) 'role not known'].join('; ');
}
