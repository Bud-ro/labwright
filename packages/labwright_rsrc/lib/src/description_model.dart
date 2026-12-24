import 'dart:convert';

/// How a field's bytes are read, as the description's type of the field lowers to one integer,
/// span, row or run.
enum LwFieldType {
  u8,
  u16,
  u32,
  u64,
  i16,
  i32,
  i64,
  f32,
  f64,
  fourcc,
  table,
  tableId,
  span,
  undecoded,
  text,
  row,
  rows,
  code,
  classed,
  bool,
}

/// What a number a field holds stands for, beyond its integer type.
enum LwFieldMeaning {
  /// A LabVIEW version held in a word: major, minor, patch, stage and build.
  versionWord,

  /// A type index, counted from 0 in the pool the table's [LwTableInfo.typesIn] names.
  typeIndex,

  /// A top-level position, counted from 1 in the pool the table's [LwTableInfo.typesIn] names.
  topPosition,
}

/// A second condition of a case: field [field], masked by [mask], equals [value].
final class LwAlso {
  const LwAlso(this.field, this.value, this.mask, this.when);
  final String field;
  final int value;
  final int mask;

  /// The name of the field's value the condition holds for, or null.
  final String? when;
}

/// What else holds of a field.
extension type const LwFieldFlags(int bits) {
  /// The field holds all ones when it has no value.
  static const nullable = LwFieldFlags(1);

  /// The enumeration of the field names some, not all, of the values the field holds.
  static const open = LwFieldFlags(2);

  /// The rows are in non-decreasing order of this field.
  static const sorted = LwFieldFlags(4);

  /// A field of a stored table whose role is not known.
  static const roleUnknown = LwFieldFlags(8);

  /// Whether every bit of [f] is set.
  bool has(LwFieldFlags f) => bits & f.bits == f.bits;
}

/// One meaning of a field whose meaning its selector gives: it holds when the selector's value,
/// masked by [mask], equals [value].
final class LwCaseInfo {
  const LwCaseInfo(
    this.value,
    this.mask,
    this.type,
    this.refersId,
    this.when, {
    this.also,
    this.meaning,
    this.nextPart,
    this.catalog,
  });
  final int value;
  final int mask;
  final LwFieldType type;

  /// A second condition that must hold too, or null.
  final LwAlso? also;

  /// What the number stands for, or null.
  final LwFieldMeaning? meaning;

  /// For a key of a catalog list: the key's next part; or null.
  final int? nextPart;

  /// The number of the table the case refers to, or null.
  final int? refersId;

  /// The name of the catalog list the case holds a key of, or null.
  final String? catalog;

  /// The name of the selector's value the case holds for, or null.
  final String? when;
}

/// One field of a table's row, each element of an array a field of its own.
final class LwFieldInfo {
  const LwFieldInfo(
    this.name,
    this.doc,
    this.offset,
    this.size,
    this.type,
    this.keyPart,
    this.refersId,
    this.values,
    this.flags,
    this.selector,
    this.cases,
    this.otherwise, [
    this.meaning,
    this.catalog,
  ]);
  final String name;
  final String doc;
  final int offset;
  final int size;
  final LwFieldType type;

  /// 0, or the part of the key `find` matches that this field is, from 1.
  final int keyPart;
  bool get isKey => keyPart != 0;

  /// The number of the table the field refers to, or null.
  final int? refersId;

  /// The C name of the enumeration or set of flags the field holds, or null.
  final String? values;
  final LwFieldFlags flags;

  /// The field of the same row this one's meaning depends on, or null.
  final String? selector;
  final List<LwCaseInfo> cases;

  /// What the field holds when no case holds: nothing, selected_table_row or next_key_part.
  final String? otherwise;

  /// What the number the field holds stands for, or null.
  final LwFieldMeaning? meaning;

  /// The name of the catalog list the field holds a key of, or null.
  final String? catalog;
}

/// One part of a table's key: the value of [field], [bits] wide, at bit [shift] of the key.
final class LwKeyPart {
  const LwKeyPart(this.field, this.shift, this.bits);
  final String field;
  final int shift;
  final int bits;
}

/// One table and the fields of its row.
final class LwTableInfo {
  const LwTableInfo(
    this.id,
    this.tableName,
    this.name,
    this.doc,
    this.rowSize,
    this.layerName,
    this.placedFields,
    this.fields, [
    this.keyPacking = const [],
    this.typesIn = 'none',
  ]);
  final int id;
  final String tableName;

  /// The C name of its row struct.
  final String name;
  final String doc;
  final int rowSize;

  /// stored or derived.
  final String layerName;

  /// Whether the extent table places single fields of this table's rows, not only whole rows.
  final bool placedFields;
  final List<LwFieldInfo> fields;

  /// How the parts of the key `find` matches pack into one integer; empty for a table without a key.
  final List<LwKeyPart> keyPacking;

  /// Which pool the type indices and top-level positions of the rows count in: none; owner, the pool
  /// whose types hold the row; pool_field, the pool the row's field `pool` names; or document, the
  /// document's pool of grammar pool.
  final String typesIn;
}

/// One value of an enumeration, or one bit of a set of flags.
final class LwValueInfo {
  const LwValueInfo(this.name, this.value, this.doc, this.observed, [this.roleUnknown = false]);
  final String name;
  final int value;
  final String doc;

  /// False for a value no examined file holds.
  final bool observed;

  /// True for a value the reader isolates but whose role is not known.
  final bool roleUnknown;
}

/// One enumeration or set of flags.
final class LwEnumInfo {
  const LwEnumInfo(this.name, this.cName, this.isFlag, this.open, this.bits, this.values);
  final String name;
  final String cName;
  final bool isFlag;
  final bool open;
  final int bits;
  final List<LwValueInfo> values;

  /// [value] by its name, or by the names of its set bits and any unnamed bits in hexadecimal; null
  /// for a value of an enumeration that has no name.
  String? text(int value) {
    if (!isFlag) {
      for (final v in values) {
        if (v.value == value) return v.name;
      }
      return null;
    }
    final parts = <String>[];
    var rest = value;
    for (final v in values) {
      if (value & v.value == v.value && rest & v.value != 0) {
        parts.add(v.name);
        rest &= ~v.value;
      }
    }
    if (rest != 0) parts.add('0x${rest.toRadixString(16)}');
    return parts.isEmpty ? 'none' : parts.join(' | ');
  }
}

/// The description of the library's tables, enumerations and sets of flags, read from the
/// description file the build tool writes from the declarations.
final class LwDescriptionModel {
  LwDescriptionModel._(this.json, this.tables, this.enums, this.byCName);
  final Map<String, dynamic> json;
  final List<LwTableInfo> tables;

  /// The enumerations and sets of flags, in declaration order.
  final List<LwEnumInfo> enums;
  final Map<String, LwEnumInfo> byCName;

  /// The description that [text], the description file, holds.
  factory LwDescriptionModel.parse(String text) {
    final json = jsonDecode(text) as Map<String, dynamic>;
    if (json['format'] != 'labwright_rsrc description') throw const FormatException('not a labwright_rsrc description');
    final enums = <LwEnumInfo>[];
    final enumsJson = (json['enums'] as List).cast<Map<String, dynamic>>();
    final flagsJson = (json['flags'] as List).cast<Map<String, dynamic>>();
    final byName = <String, LwEnumInfo>{};
    for (final e in enumsJson) {
      byName[e['name'] as String] = LwEnumInfo(
        e['name'] as String,
        e['c_name'] as String,
        false,
        e['open'] == true,
        (e['backing'] as Map)['bits'] as int,
        [
          for (final v in (e['values'] as List).cast<Map<String, dynamic>>())
            LwValueInfo(
              v['name'] as String,
              (v['value'] as int).toUnsigned(32),
              docText(v['doc'] as Map<String, dynamic>),
              v['observed'] != false,
              v['role_unknown'] == true,
            ),
        ],
      );
    }
    for (final e in flagsJson) {
      byName[e['name'] as String] = LwEnumInfo(
        e['name'] as String,
        e['c_name'] as String,
        true,
        false,
        (e['backing'] as Map)['bits'] as int,
        [
          for (final v in (e['bits'] as List).cast<Map<String, dynamic>>())
            if (v['alias_of'] == null)
              LwValueInfo(
                v['name'] as String,
                v['mask'] as int,
                docText(v['doc'] as Map<String, dynamic>),
                v['observed'] != false,
                v['role_unknown'] == true,
              ),
        ],
      );
    }
    for (final o in (json['order'] as List).cast<Map<String, dynamic>>()) {
      if (byName[o['name']] case final e?) enums.add(e);
    }
    final tablesJson = (json['tables'] as List).cast<Map<String, dynamic>>();
    final ids = {for (final t in tablesJson) t['name'] as String: t['id'] as int};
    final tables = [for (final t in tablesJson) _table(t, ids, byName)];
    return LwDescriptionModel._(json, tables, enums, {for (final e in enums) e.cName: e});
  }

  /// [doc] as one text: its summary, then its body, a blank line before each paragraph or item.
  static String docText(Map<String, dynamic> doc) {
    final summary = doc['summary'] as String, body = doc['body'] as String;
    return (body.isEmpty ? summary : '$summary\n$body').split('\n').where((l) => l.isNotEmpty).join('\n\n');
  }

  static LwTableInfo _table(Map<String, dynamic> t, Map<String, int> ids, Map<String, LwEnumInfo> enums) {
    final fieldsJson = (t['fields'] as List).cast<Map<String, dynamic>>();
    final selectsTable = {
      for (final f in fieldsJson)
        if (f['selector'] case final Map<String, dynamic> s when s['otherwise'] == 'selected_table_row')
          s['field'] as String,
    };
    final fields = <LwFieldInfo>[];
    for (final f in fieldsJson) {
      final type = f['type'] as Map<String, dynamic>;
      final name = f['name'] as String;
      final flags = (f['sorted'] == true ? 4 : 0) | (f['role_unknown'] == true ? 8 : 0);
      final doc = docText(f['doc'] as Map<String, dynamic>);
      if (type['kind'] == 'array') {
        final shape = _shape(type['element'] as Map<String, dynamic>, ids, enums, false);
        final names = (type['names'] as List).cast<String>();
        final size = (f['size'] as int) ~/ names.length;
        for (final (i, e) in names.indexed) {
          fields.add(
            LwFieldInfo(
              '${name}_$e',
              doc,
              (f['offset'] as int) + i * size,
              size,
              shape.type,
              0,
              shape.refers,
              shape.values,
              LwFieldFlags(flags | shape.flags),
              null,
              const [],
              null,
              shape.meaning,
            ),
          );
        }
        continue;
      }
      final shape = _shape(type, ids, enums, selectsTable.contains(name));
      final selector = f['selector'] as Map<String, dynamic>?;
      final cases = [
        for (final c in ((selector?['cases'] as List?) ?? const []).cast<Map<String, dynamic>>())
          LwCaseInfo(
            c['value'] as int,
            c['mask'] as int,
            switch ((c['is'] as Map)['kind'] as String) {
              'int' || 'type_index' || 'top_position' =>
                shape.type == LwFieldType.u8 || shape.type == LwFieldType.u16 ? shape.type : LwFieldType.u32,
              'fourcc' => LwFieldType.fourcc,
              'span' => LwFieldType.span,
              'text' => LwFieldType.text,
              'row' => LwFieldType.row,
              'rows' => LwFieldType.rows,
              _ => LwFieldType.code,
            },
            switch (c['is'] as Map<String, dynamic>) {
              {'table': final String table} => ids[table],
              {'kind': 'text'} => ids['utf8_text'],
              _ => null,
            },
            c['when'] as String?,
            also: switch (c['also']) {
              final Map<String, dynamic> a => LwAlso(
                a['field'] as String,
                a['value'] as int,
                a['mask'] as int,
                a['when'] as String?,
              ),
              _ => null,
            },
            meaning: switch ((c['is'] as Map)['kind']) {
              'type_index' => LwFieldMeaning.typeIndex,
              'top_position' => LwFieldMeaning.topPosition,
              _ => null,
            },
            nextPart: (c['is'] as Map)['next_part'] as int?,
            catalog: (c['is'] as Map)['catalog'] as String?,
          ),
      ];
      fields.add(
        LwFieldInfo(
          name,
          doc,
          f['offset'] as int,
          f['size'] as int,
          shape.type,
          f['key_part'] as int,
          shape.refers,
          shape.values,
          LwFieldFlags(flags | shape.flags),
          selector?['field'] as String?,
          cases,
          selector?['otherwise'] as String?,
          shape.meaning,
          type['catalog'] as String?,
        ),
      );
    }
    return LwTableInfo(
      t['id'] as int,
      t['name'] as String,
      t['row_c_name'] as String,
      docText(t['doc'] as Map<String, dynamic>),
      t['row_size'] as int,
      t['layer'] as String,
      t['placed_fields'] == true,
      fields,
      [
        for (final k in ((t['key_packing'] as List?) ?? const []).cast<Map<String, dynamic>>())
          LwKeyPart(k['field'] as String, k['shift'] as int, k['bits'] as int),
      ],
      t['types_in'] as String? ?? 'none',
    );
  }

  static LwFieldType _int(int bits, bool signed) => switch ((bits, signed)) {
    (8, false) => LwFieldType.u8,
    (16, false) => LwFieldType.u16,
    (32, false) => LwFieldType.u32,
    (64, false) => LwFieldType.u64,
    (16, true) => LwFieldType.i16,
    (32, true) => LwFieldType.i32,
    (64, true) => LwFieldType.i64,
    _ => throw FormatException('no field type of $bits bits'),
  };

  static ({LwFieldType type, int? refers, String? values, int flags, LwFieldMeaning? meaning}) _shape(
    Map<String, dynamic> type,
    Map<String, int> ids,
    Map<String, LwEnumInfo> enums,
    bool selectsTable,
  ) {
    int? refers(String key) => ids[type[key] as String];
    final bits = type['bits'] as int? ?? 0;
    return switch (type['kind'] as String) {
      'int' => (type: _int(bits, type['signed'] == true), refers: null, values: null, flags: 0, meaning: null),
      'nullable' => (type: _int(bits, false), refers: null, values: null, flags: 1, meaning: null),
      'reserved' => (type: _int(bits, false), refers: null, values: null, flags: 0, meaning: null),
      'bool' => (type: LwFieldType.bool, refers: null, values: null, flags: 0, meaning: null),
      'float' => (
        type: bits == 64 ? LwFieldType.f64 : LwFieldType.f32,
        refers: null,
        values: null,
        flags: 0,
        meaning: null,
      ),
      'float_bits' => (type: LwFieldType.f32, refers: null, values: null, flags: 0, meaning: null),
      'version_word' => (
        type: LwFieldType.u32,
        refers: null,
        values: null,
        flags: 0,
        meaning: LwFieldMeaning.versionWord,
      ),
      'type_index' => (type: LwFieldType.u32, refers: null, values: null, flags: 0, meaning: LwFieldMeaning.typeIndex),
      'top_position' => (
        type: LwFieldType.u32,
        refers: null,
        values: null,
        flags: 0,
        meaning: LwFieldMeaning.topPosition,
      ),
      'fourcc' => (type: LwFieldType.fourcc, refers: null, values: null, flags: 0, meaning: null),
      'key' => (
        type: type['fourcc'] == true ? LwFieldType.fourcc : LwFieldType.code,
        refers: null,
        values: null,
        flags: 0,
        meaning: null,
      ),
      'table' => (
        type: selectsTable ? LwFieldType.table : LwFieldType.tableId,
        refers: null,
        values: null,
        flags: 0,
        meaning: null,
      ),
      'row' => (
        type: LwFieldType.row,
        refers: refers('table'),
        values: null,
        flags: type['optional'] == true ? 1 : 0,
        meaning: null,
      ),
      'any_row' => (type: LwFieldType.row, refers: null, values: null, flags: 0, meaning: null),
      'run' => (type: LwFieldType.rows, refers: refers('table'), values: null, flags: 0, meaning: null),
      'span' => switch (type['span'] as String) {
        'text' => (type: LwFieldType.text, refers: ids['utf8_text'], values: null, flags: 0, meaning: null),
        'utf8' => (type: LwFieldType.text, refers: null, values: null, flags: 0, meaning: null),
        'bytes' => (type: LwFieldType.span, refers: null, values: null, flags: 0, meaning: null),
        'undecoded' => (type: LwFieldType.undecoded, refers: null, values: null, flags: 0, meaning: null),
        _ => (type: LwFieldType.classed, refers: null, values: null, flags: 0, meaning: null),
      },
      'enum' || 'flags' => switch (enums[type['name'] as String]!) {
        final e => (
          type: (type['c_type'] as String).startsWith('int') ? LwFieldType.i32 : _int(e.bits, false),
          refers: null,
          values: e.cName,
          flags: e.open ? 2 : 0,
          meaning: null,
        ),
      },
      final kind => throw FormatException('a field of kind $kind'),
    };
  }
}
