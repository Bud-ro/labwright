import 'dart:convert';
import 'dart:io';

const description = '../../native/rsrc/description/labwright_rsrc.json';
const output = 'lib/src/model.g.dart';

const _keywords = {
  'assert', 'break', 'case', 'catch', 'class', 'const', 'continue', 'default', 'do', 'else', 'enum', 'extends', //
  'false', 'final', 'finally', 'for', 'if', 'in', 'is', 'new', 'null', 'rethrow', 'return', 'super', 'switch', //
  'this', 'throw', 'true', 'try', 'var', 'void', 'while', 'with', 'hashCode', 'runtimeType', 'toString', //
  'noSuchMethod', 'int', 'double', 'bool', 'num', 'String', 'List', 'Object', 'dynamic', 'Type',
};
const _viewMembers = {'address', 'memberValues'};
const _enumMembers = {'values', 'index', 'name', 'value', 'of'};
const _openEnumMembers = {'value', 'name'};
const _flagsMembers = {'bits'};
const _ints = {'u8', 'u16', 'u32', 'u64', 'i8', 'i16', 'i32', 'i64', 'usize'};
const _native = {
  'u8': 'Uint8', 'u16': 'Uint16', 'u32': 'Uint32', 'u64': 'Uint64', 'i8': 'Int8', 'i16': 'Int16', 'i32': 'Int32', //
  'i64': 'Int64', 'usize': 'Size', 'f32': 'Float', 'f64': 'Double', 'bool': 'Bool', 'void': 'Void',
};
const _sizes = {
  'u8': 1,
  'u16': 2,
  'u32': 4,
  'u64': 8,
  'i8': 1,
  'i16': 2,
  'i32': 4,
  'i64': 8,
  'usize': 8,
  'f32': 4,
  'f64': 8,
  'bool': 1,
};
const _typedLists = {
  'u8': 'Uint8List',
  'u16': 'Uint16List',
  'u32': 'Uint32List',
  'i32': 'Int32List',
  'f32': 'Float32List',
  'f64': 'Float64List',
};
const _pointerSize = 8;
const _sliceSize = 16;
const _docWidth = 110;

Future<void> main() async => File(output).writeAsStringSync(await formatted(generate()));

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

typedef _Json = Map<String, Object?>;

String _camel(String name, [Set<String> taken = const {}]) {
  final parts = name.split('_').where((p) => p.isNotEmpty).toList();
  final joined = parts.first + parts.skip(1).map((p) => p[0].toUpperCase() + p.substring(1)).join();
  return _keywords.contains(joined) || taken.contains(joined) ? '$joined\$' : joined;
}

String _doc(String? text, {String prefix = '', String suffix = ''}) {
  final body = text ?? '';
  final all = [
    if (prefix.isNotEmpty) body.isEmpty ? '$prefix.' : '$prefix: $body' else body,
    if (suffix.isNotEmpty) suffix,
  ].where((p) => p.isNotEmpty).join(' ');
  if (all.isEmpty) return '';
  final out = StringBuffer();
  for (final (i, paragraph) in all.split('\n\n').indexed) {
    if (i != 0) out.writeln('///');
    var line = StringBuffer('///');
    for (final word in paragraph.split(' ')) {
      if (line.length + 1 + word.length > _docWidth && line.length > 3) {
        out.writeln(line);
        line = StringBuffer('///');
      }
      line.write(' $word');
    }
    out.writeln(line);
  }
  return out.toString();
}

/// Generates the Dart binding of the description: a native function per function, an ffi struct class and a
/// view per struct, a Dart enum per closed enum and an extension type per open enum and set of flags.
String generate() => _Generator(jsonDecode(File(description).readAsStringSync()) as _Json).run();

final class _Generator {
  _Generator(this.json) : types = {for (final t in (json['types']! as List).cast<_Json>()) t['name']! as String: t};

  final _Json json;
  final Map<String, _Json> types;
  final out = StringBuffer();

  _Json _named(Object? type) => types[(type! as _Json)['ref']]!;

  String _kind(Object? type) => type is String ? type : (type! as _Json).keys.first;

  int _size(Object? type) => switch (_kind(type)) {
    'text' || 'slice' => _sliceSize,
    'pointer' => _pointerSize,
    'array' => _size((type! as _Json)['array']) * ((type as _Json)['len']! as int),
    'ref' => switch (_named(type)) {
      {'size': final int size} => size,
      {'backing': final String backing} => _sizes[backing]!,
      _ => throw StateError('no size of $type'),
    },
    final scalar => _sizes[scalar]!,
  };

  String _ffi(Object? type) => switch (_kind(type)) {
    'text' || 'slice' => 'LwSliceStruct',
    'pointer' => 'Pointer<${_ffi((type! as _Json)['pointer'])}>',
    'array' => _ffi((type! as _Json)['array']),
    'ref' => switch (_named(type)) {
      {'kind': 'struct', 'name': final String n} => 'Lw${n}Struct',
      {'kind': 'union', 'name': final String n} => 'Lw${n}Union',
      {'backing': final String backing} => _native[backing]!,
      _ => throw StateError('no ffi type of $type'),
    },
    final scalar => _native[scalar]!,
  };

  /// The Dart type of a value of `type` and the expression that reads it at address `a` of the document `o`.
  (String, String) _read(Object? type, String a, String o) {
    switch (_kind(type)) {
      case 'bool':
        return ('bool', '_u8($a) != 0');
      case 'f32' || 'f64':
        return ('double', '_${_kind(type)}($a)');
      case 'text':
        return ('String', '_text($a)');
      case 'slice':
        final element = (type! as _Json)['slice'];
        if (_typedLists[element] case final list? when _ints.contains(element)) return (list, '_${element}s($a, $o)');
        final (t, e) = _read(element, 'e', 'o');
        final at = e == '$t._(e, o)' ? '$t._' : '(int e, _Owner? o) => $e';
        return ('List<$t>', 'LwSlice<$t>._($a, ${_size(element)}, $at, $o)');
      case 'array':
        final element = (type! as _Json)['array'];
        return (_typedLists[element]!, '_${element}n($a, ${(type as _Json)['len']}, $o)');
      case 'pointer':
        final pointer = type! as _Json;
        final (t, e) = _read(pointer['pointer'], 'p', o);
        if (pointer['nullable'] != true) return (t, e.replaceAll(RegExp(r'\bp\b'), '_ptr($a)'));
        return ('$t?', '_maybe(_ptr($a), ${e == '_text(p)' ? '_text' : '(p) => $e'})');
      case 'ref':
        final named = _named(type);
        final dart = 'Lw${named['name']}';
        return switch (named['kind']) {
          'struct' => (dart, '$dart._($a, $o)'),
          'flags' => (dart, '$dart(_${_scalar(named['backing'])}($a))'),
          'enum' when named['open'] == true => (dart, '$dart(_${_scalar(named['backing'])}($a))'),
          'enum' => (dart, '$dart.of(_${_scalar(named['backing'])}($a))'),
          _ => throw StateError('no reading of $type'),
        };
      case final scalar:
        return ('int', '_${_scalar(scalar)}($a)');
    }
  }

  String _scalar(Object? backing) => backing == 'usize' ? 'u64' : backing! as String;

  /// The member's value as [LwRef.memberValues] gives it: a view as an [LwRef], a list of views as a list of them.
  String _boxed(Object? type, String getter) {
    final (t, _) = _read(type, 'a', '_owner');
    final view = RegExp(r'^(List<)?Lw(\w+)\??>?\??$').firstMatch(t);
    if (view == null || !types.containsKey(view[2]) || types[view[2]]!['kind'] != 'struct') return getter;
    return view[1] != null ? "_refs('${view[2]}', $getter)" : "_ref('${view[2]}', $getter)";
  }

  String run() {
    out.writeln(
      '// GENERATED by tool/gen_binding.dart from native/rsrc/description/labwright_rsrc.json. Do not edit.',
    );
    out.writeln("part of 'document.dart';\n");
    out.writeln('/// The version of the C interface the binding was generated for.');
    out.writeln('const lwAbiVersion = ${json['abi_version']};\n');
    for (final f in (json['functions']! as List).cast<_Json>()) {
      _function(f);
    }
    out.writeln('final class LwSliceStruct extends Struct {');
    out.writeln('  external Pointer<Void> ptr;\n  @Size()\n  external int len;\n}\n');
    for (final t in types.values) {
      switch (t['kind']) {
        case 'enum' when t['open'] == true:
          _openEnum(t);
        case 'enum':
          _enum(t);
        case 'flags':
          _flags(t);
        case 'struct':
          _ffiClass(t, 'Struct');
          _view(t);
        case 'union':
          _ffiClass(t, 'Union');
      }
    }
    out.writeln('List<(String, Object?)> _members(String type, int address, _Owner? owner) => switch (type) {');
    for (final t in types.values.where((t) => t['kind'] == 'struct')) {
      out.writeln("  '${t['name']}' => Lw${t['name']}._(address, owner).memberValues,");
    }
    out.writeln("  _ => throw ArgumentError.value(type, 'type', 'no struct of the description'),\n};");
    out.writeln(
      '\n/// The size dart:ffi gives the class of each struct and union, by name, which a test holds to the description.',
    );
    out.writeln('Map<String, int> get lwStructSizes => {');
    for (final t in types.values.where((t) => t['kind'] == 'struct' || t['kind'] == 'union')) {
      out.writeln("  '${t['name']}': sizeOf<Lw${t['name']}${t['kind'] == 'struct' ? 'Struct' : 'Union'}>(),");
    }
    out.writeln('};');
    return out.toString();
  }

  void _function(_Json f) {
    String dart(Object? t) => t == 'void' ? 'void' : (_kind(t) == 'pointer' ? _ffi(t) : 'int');
    String native(Object? t) => t == 'void' ? 'Void' : _ffi(t);
    final params = (f['params']! as List).cast<_Json>();
    final signature = '${native(f['returns'])} Function(${params.map((p) => native(p['type'])).join(', ')})';
    out.write(_doc(f['doc'] as String?));
    out.writeln("@Native<$signature>(symbol: '${f['symbol']}', assetId: 'package:labwright_rsrc/${json['library']}')");
    out.writeln(
      'external ${dart(f['returns'])} _lw${_camel(f['name']! as String).replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase())}'
      '(${params.map((p) => '${dart(p['type'])} ${_camel(p['name']! as String)}').join(', ')});\n',
    );
  }

  List<_Json> _values(_Json t) => (t[t['kind'] == 'flags' ? 'fields' : 'values']! as List).cast<_Json>();

  void _enum(_Json t) {
    final values = _values(t);
    final dense = values.indexed.every((e) => e.$2['value'] == e.$1);
    out.write(_doc(t['doc'] as String?));
    out.writeln('enum Lw${t['name']} {');
    for (final v in values) {
      out.write(_doc(v['doc'] as String?));
      out.writeln('${_camel(v['name']! as String, _enumMembers)}${dense ? '' : '(${v['value']})'},');
    }
    out.writeln(';');
    if (dense) {
      out.writeln('  int get value => index;\n');
      out.writeln('  static Lw${t['name']} of(int value) => values[value];');
    } else {
      out.writeln('  const Lw${t['name']}(this.value);\n  final int value;\n');
      out.writeln('  static Lw${t['name']} of(int value) => switch (value) {');
      for (final v in values) {
        out.writeln('    ${v['value']} => ${_camel(v['name']! as String, _enumMembers)},');
      }
      out.writeln("    _ => throw ArgumentError.value(value, 'value', 'no Lw${t['name']}'),\n  };");
    }
    out.writeln('}\n');
  }

  void _openEnum(_Json t) {
    final name = 'Lw${t['name']}';
    out.write(_doc(t['doc'] as String?, suffix: 'Values not named here are kept as they are.'));
    out.writeln('extension type const $name(int value) {');
    for (final v in _values(t)) {
      out.write(_doc(v['doc'] as String?));
      out.writeln('static const ${_camel(v['name']! as String, _openEnumMembers)} = $name(${v['value']});');
    }
    out.writeln('\n  /// The name of the value, or null for a value not named here.');
    out.writeln('  String? get name => switch (value) {');
    for (final v in _values(t)) {
      out.writeln("    ${v['value']} => '${_camel(v['name']! as String).replaceAll(r'$', '')}',");
    }
    out.writeln('    _ => null,\n  };\n}\n');
  }

  void _flags(_Json t) {
    final name = 'Lw${t['name']}';
    out.write(_doc(t['doc'] as String?));
    out.writeln('extension type const $name(int bits) {');
    for (final f in _values(t)) {
      final (type, bit) = (f['type'], f['bit']! as int);
      out.write(_doc(f['doc'] as String?));
      final field = _camel(f['name']! as String, _flagsMembers);
      if (type == 'bool') {
        out.writeln('bool get $field => bits & ${1 << bit} != 0;');
      } else if (type is String) {
        out.writeln('int get $field => bits >> $bit & ${(1 << int.parse(type.substring(1))) - 1};');
      } else {
        final e = _named(type);
        final mask = (1 << (e['bits']! as int)) - 1;
        out.writeln(
          'Lw${e['name']} get $field => Lw${e['name']}${e['open'] == true ? '' : '.of'}(bits >> $bit & $mask);',
        );
      }
    }
    out.writeln('}\n');
  }

  void _ffiClass(_Json t, String base) {
    out.writeln('final class Lw${t['name']}$base extends $base {');
    for (final m in (t['members']! as List).cast<_Json>()) {
      final type = m['type'];
      final field = _camel(m['name']! as String);
      final ffi = _ffi(type);
      if (_kind(type) == 'array') {
        out.writeln('  @Array(${(type! as _Json)['len']})\n  external Array<$ffi> $field;');
      } else if (_native.containsValue(ffi)) {
        out.writeln(
          '  @$ffi()\n  external ${ffi == 'Bool' ? 'bool' : (ffi == 'Float' || ffi == 'Double' ? 'double' : 'int')} $field;',
        );
      } else {
        out.writeln('  external $ffi $field;');
      }
    }
    out.writeln('}\n');
  }

  void _view(_Json t) {
    final name = 'Lw${t['name']}';
    final members = (t['members']! as List).cast<_Json>();
    final listed = <(String, String)>[];
    out.write(_doc(t['doc'] as String?));
    out.writeln('final class $name extends LwView {');
    out.writeln('  $name._(super.address, super.owner) : super._();\n');
    for (final m in members) {
      final at = m['offset'] == 0 ? 'address' : 'address + ${m['offset']}';
      final union = _kind(m['type']) == 'ref' ? _named(m['type']) : null;
      if (union != null && union['kind'] == 'union') {
        final tag = members.firstWhere((x) => x['name'] == m['tag']);
        final (_, tagRead) = _read(
          tag['type'],
          tag['offset'] == 0 ? 'address' : 'address + ${tag['offset']}',
          '_owner',
        );
        final raw = tagRead.replaceFirstMapped(RegExp(r'^Lw\w+(?:\.of)?\((.*)\)$'), (x) => x[1]!);
        for (final u in (union['members']! as List).cast<_Json>()) {
          final tags = _tags(union, u);
          if (tags.isEmpty) continue;
          final (type, read) = _read(u['type'], at, '_owner');
          final name = m['name'] == 'as' ? u['name']! as String : '${m['name']}_${u['name']}';
          final field = _camel(name, _viewMembers);
          if (m['name'] != 'as' && u['type'] is String) {
            out.write(_doc(u['doc'] as String?));
            out.writeln('$type get $field => $read;');
            listed.add((name, _boxed(u['type'], field)));
            continue;
          }
          out.write(_doc(u['doc'] as String?, prefix: 'Null unless `${m['tag']}` selects it'));
          final select = tags.length == 1
              ? '$raw == ${tags.single} ? $read : null'
              : 'switch ($raw) { ${tags.join(' || ')} => $read, _ => null }';
          out.writeln('${type.endsWith('?') ? type : '$type?'} get $field => $select;');
          listed.add((name, _boxed(u['type'], field)));
        }
        continue;
      }
      final (type, read) = _read(m['type'], at, '_owner');
      final field = _camel(m['name']! as String, _viewMembers);
      out.write(_doc(m['doc'] as String?, prefix: m['computed'] == true ? 'Computed by parse' : ''));
      out.writeln('$type get $field => $read;');
      listed.add((m['name']! as String, _boxed(m['type'], field)));
    }
    out.writeln('\n  /// The name and value of each member, as [LwRef.memberValues] gives them.');
    out.writeln(
      '  List<(String, Object?)> get memberValues => [${listed.map((e) => "('${e.$1}', ${e.$2})").join(', ')}];',
    );
    out.writeln('}\n');
  }

  /// The tags that select union member `u`: its own, and those of each member of another struct that leads with
  /// `u`'s as its base, which a pointer to it is also a pointer to.
  List<int> _tags(_Json union, _Json u) {
    final target = _structOf(u['type']);
    return [
      for (final other in (union['members']! as List).cast<_Json>())
        if (other == u ||
            (target != null && _structOf(other['type']) != target && _leadsWith(_structOf(other['type']), target)))
          ...(other['tags']! as List).cast<int>(),
    ]..sort();
  }

  String? _structOf(Object? type) => switch (type) {
    {'pointer': {'ref': final String name}} => name,
    _ => null,
  };

  bool _leadsWith(String? struct, String base) {
    if (struct == null) return false;
    if (struct == base) return true;
    final first = (types[struct]!['members']! as List).cast<_Json>().first;
    return first['base'] == true && _leadsWith((first['type']! as _Json)['ref'] as String?, base);
  }
}
