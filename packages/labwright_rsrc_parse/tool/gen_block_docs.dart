/// Renders every block file's byte diagram from its layout classes and writes
/// `lib/src/generated/block_docs.dart`, the field names, types and doc comments the inspector
/// shows at run time. Run: `dart run tool/gen_block_docs.dart`; CI fails if the output differs.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:labwright_rsrc_parse/src/byte_layout.dart';

import 'block_schema.dart' as schema;
import 'catalogue_schema.dart';

const _fenceOpen = '/// ```text';
const _fenceClose = '/// ```';
const _minOffsetWidth = 7;
const _minSizeWidth = 5;
const _minNameWidth = 8;
const _minTypeWidth = 6;
const _lineWidth = 110;

/// The last line of a `static const` declaration: a `;`, then at most a trailing comment.
final _declarationEnd = RegExp(r';\s*(?://.*)?$');

/// A getter, operator or instance field declaration at class-member indent.
final _accessor = RegExp(
  r'^  (?:late )?(?:final )?[\w<>?,() ]+ (?:get \w+|operator \S+\()|^  (?:late )?final [\w<>?]+ \w+;',
);

void main() {
  final package = File.fromUri(Platform.script).parent.parent.path;
  final lib = Directory('$package/lib/src');
  final files = [
    ...Directory('${lib.path}/blocks').listSync().whereType<File>().where((f) => f.path.endsWith('.dart')),
    File('${lib.path}/pth0.dart'),
  ]..sort((a, b) => a.path.compareTo(b.path));
  final classes = <String, _LayoutClass>{};
  final byFile = <File, List<_LayoutClass>>{};
  for (final file in files) {
    final parsed = _parseClasses(file);
    byFile[file] = parsed;
    for (final c in parsed) {
      if (classes.containsKey(c.name)) throw StateError('${c.name} is declared twice');
      classes[c.name] = c;
    }
  }
  for (final c in _declaredClasses()) {
    if (classes.containsKey(c.name)) throw StateError('${c.name} is declared twice');
    classes[c.name] = c;
  }
  for (final c in classes.values) {
    c.resolve(classes);
  }
  final nested = {
    for (final c in classes.values)
      for (final field in c.fields)
        if (field.entryClass != null) field.entryClass!,
  };
  final tagsOf = _tagsByClass(File('${lib.path}/block_tag.dart'), classes);
  for (final MapEntry(key: file, value: parsed) in byFile.entries) {
    final top = [
      for (final c in parsed)
        if (!nested.contains(c.name)) c,
    ];
    if (top.isEmpty) continue;
    final lines = file.readAsLinesSync();
    final open = lines.lastIndexOf(_fenceOpen);
    final close = open < 0 ? -1 : lines.indexOf(_fenceClose, open + 1);
    if (open < 0 || close < 0) throw StateError('${file.path}: no ```text fence in the library doc comment');
    lines.replaceRange(open + 1, close, [
      for (final c in top) ...[
        if (top.length > 1) '/// ${(tagsOf[c.name]?.map((t) => t.$2) ?? [c.name]).join(' / ')}:',
        ..._render(c, classes),
      ],
    ]);
    file.writeAsStringSync('${lines.join('\n')}\n');
  }
  final docs = File('${lib.path}/generated/block_docs.dart')
    ..parent.createSync()
    ..writeAsStringSync(_docsSource(tagsOf, classes));
  final views = File('${lib.path}/generated/block_views.dart')..writeAsStringSync(_viewsSource(classes));
  final format = Process.runSync('dart', ['format', docs.path, views.path]);
  if (format.exitCode != 0) throw StateError('dart format failed: ${format.stderr}');
  File('$package/native/zig/src/block_layouts.zig').writeAsStringSync(_layoutsZig());
}

/// One `static const` field of a layout class: its identifier, doc comment and initializer.
final class _FieldDecl {
  _FieldDecl(this.name, this.doc, this.initializer);

  final String name;

  /// The field's trailing `//` comment, else the doc comment of the first documented getter,
  /// operator or instance field of the class that reads it, else that of the one sharing its
  /// name.
  String doc;

  final String initializer;

  /// The name as documented: the identifier without a leading underscore.
  String get shownName => name.startsWith('_') ? name.substring(1) : name;

  Field? _field;

  bool get resolved => _field != null;

  Field get field => _field!;

  set field(Field value) => _field = value;

  /// The class whose layout an [Entries] or [Struct] field repeats.
  String? entryClass;

  /// The identifier of the field holding the count of a counted run.
  String? countName;

  /// The identifier of the field holding the length of the record a sized run ends.
  String? sizedName;

  String get type {
    final base = switch (field) {
      Entries(:final length) => '$entryClass[${length ?? countName ?? ''}]',
      Struct() => entryClass!,
      final f => f.typeName.replaceFirst('[]', '[${countName ?? ''}]'),
    };
    return field.optional ? '$base?' : base;
  }
}

/// An `abstract final class` whose `static const` members are [Field]s and a `layout`.
final class _LayoutClass {
  _LayoutClass(this.name, this.decls, this.layoutNames);

  final String name;

  final List<_FieldDecl> decls;

  final List<String> layoutNames;

  late final ByteLayout layout;

  bool _resolved = false;

  List<_FieldDecl> get fields => [for (final n in layoutNames) decls.firstWhere((d) => d.name == n)];

  void resolve(Map<String, _LayoutClass> classes) {
    if (_resolved) return;
    _resolved = true;
    final byName = <String, Field>{};
    for (final decl in decls) {
      if (!decl.resolved) decl.field = _evaluate(decl, byName, classes);
      byName[decl.name] = decl.field;
    }
    layout = ByteLayout([for (final f in fields) f.field]);
  }
}

/// Parses every class declaring a `static const … = ByteLayout([...])`: its `static const`
/// fields, each documented by its trailing `//` comment or by the accessor that reads or is
/// named after it, and each layout's field list. A class with
/// several layouts yields one [_LayoutClass] per layout, named `Class.member` except for
/// `layout`, which keeps the class name.
List<_LayoutClass> _parseClasses(File file) {
  final lines = file.readAsLinesSync();
  final out = <_LayoutClass>[];
  final classOpen = RegExp(r'^(?:abstract |final |sealed |base )*class (\w+)\b[^{]*\{$');
  final layoutDecl = RegExp(r'^static const (\w+) = ByteLayout\(');
  var i = 0;
  while (i < lines.length) {
    final match = classOpen.firstMatch(lines[i]);
    if (match == null) {
      i++;
      continue;
    }
    final name = match.group(1)!;
    final body = lines.sublist(i + 1, lines.indexOf('}', i));
    i += body.length + 2;
    if (!body.any((line) => layoutDecl.hasMatch(line.trim()))) continue;
    final decls = <_FieldDecl>[];
    final layouts = <String, List<String>>{};
    final accessors = <(String doc, String text)>[];
    final doc = <String>[];
    for (var j = 0; j < body.length; j++) {
      final line = body[j].trim();
      if (line.startsWith('///')) {
        doc.add(line.substring(3).trim());
      } else if (line.startsWith('@')) {
        continue;
      } else if (_accessor.hasMatch(body[j])) {
        final text = StringBuffer(body[j]);
        while (j + 1 < body.length && (body[j + 1].startsWith('   ') || body[j + 1].startsWith('  }'))) {
          text.write(body[++j]);
        }
        if (doc.isNotEmpty) accessors.add((_docText(doc), text.toString()));
        doc.clear();
      } else if (line.startsWith('static const ')) {
        final buffer = StringBuffer(line);
        while (!_declarationEnd.hasMatch(body[j])) {
          j++;
          buffer.write(' ${body[j].trim()}');
        }
        final decl = RegExp(
          r'^static const (?:[\w<>?]+ )?(\w+) = (.*?);\s*(?://\s*(.*))?$',
        ).firstMatch(buffer.toString());
        if (decl == null) throw StateError('${file.path}: cannot parse `$buffer`');
        final memberName = decl.group(1)!;
        final initializer = decl.group(2)!;
        final list = RegExp(r'^ByteLayout\(\[(.*?),?\]\)$').firstMatch(initializer);
        if (list != null) {
          layouts[memberName] = [
            for (final n in list.group(1)!.split(','))
              if (n.trim().isNotEmpty) n.trim(),
          ];
        } else if (RegExp(r'^[A-Z]\w*\(').hasMatch(initializer)) {
          decls.add(_FieldDecl(memberName, _docText(doc.isEmpty ? [?decl.group(3)] : doc), initializer));
        }
        doc.clear();
      } else if (line.isNotEmpty) {
        doc.clear();
      }
    }
    for (final decl in decls) {
      if (decl.doc.isNotEmpty) continue;
      final reads = RegExp('\\b${decl.name}\\b');
      final named = RegExp('\\b(?:get |operator |final [\\w<>?]+ )${decl.shownName}\\b');
      decl.doc =
          accessors.where((a) => reads.hasMatch(a.$2)).map((a) => a.$1).firstOrNull ??
          accessors.where((a) => named.hasMatch(a.$2)).map((a) => a.$1).firstOrNull ??
          '';
    }
    for (final MapEntry(key: member, value: names) in layouts.entries) {
      out.add(_LayoutClass(member == 'layout' ? name : '$name.$member', decls, names));
    }
  }
  return out;
}

/// Joins doc lines into one sentence run, spelling `[Name]` references as plain names.
String _docText(List<String> lines) =>
    lines.join(' ').replaceAllMapped(RegExp(r'\[([A-Za-z_][\w.]*)\]'), (m) => m.group(1)!);

/// Builds the [Field] a `static const` initializer denotes; [siblings] resolves `count:`
/// references and [classes] the `X.layout` of an [Entries] or [Struct].
Field _evaluate(_FieldDecl decl, Map<String, Field> siblings, Map<String, _LayoutClass> classes) {
  final call = RegExp(r'^(\w+)\((.*)\)$').firstMatch(decl.initializer);
  if (call == null) throw StateError('cannot parse `${decl.initializer}`');
  final ctor = call.group(1)!;
  final positional = <String>[];
  final named = <String, String>{};
  for (final arg in _splitArgs(call.group(2)!)) {
    final colon = arg.indexOf(':');
    if (colon < 0) {
      positional.add(arg);
    } else {
      named[arg.substring(0, colon).trim()] = arg.substring(colon + 1).trim();
    }
  }
  final offset = int.parse(positional[0]);
  final optional = named['optional'] == 'true';
  final endian = switch (named['endian']) {
    null || 'Endian.big' => Endian.big,
    'Endian.little' => Endian.little,
    final other => throw StateError('${decl.name}: unknown endian `$other`'),
  };
  Scalar? count;
  if (named case {'count': final name}) {
    decl.countName = name.startsWith('_') ? name.substring(1) : name;
    count = siblings[name] as Scalar? ?? (throw StateError('${decl.name}: count `$name` is not a scalar field'));
  }
  Scalar? sized;
  if (named case {'sized': final name}) {
    decl.sizedName = name.startsWith('_') ? name.substring(1) : name;
    sized = siblings[name] as Scalar? ?? (throw StateError('${decl.name}: size `$name` is not a scalar field'));
  }
  final size = named['size'] == null ? null : int.parse(named['size']!);
  final length = named['length'] == null ? null : int.parse(named['length']!);
  ByteLayout entryLayout() {
    final className = positional[1].replaceFirst(RegExp(r'\.layout$'), '');
    final entry = classes[className] ?? (throw StateError('${decl.name}: no layout class $className'));
    decl.entryClass = className;
    entry.resolve(classes);
    return entry.layout;
  }

  return switch (ctor) {
    'U8' => U8(offset, optional: optional),
    'U16' => U16(offset, endian: endian, optional: optional),
    'U32' => U32(offset, endian: endian, optional: optional),
    'I16' => I16(offset, endian: endian, optional: optional),
    'I32' => I32(offset, endian: endian, optional: optional),
    'F32' => F32(offset, endian: endian, optional: optional),
    'PackedWord' => PackedWord(offset, optional: optional),
    'FourCc' => FourCc(offset, optional: optional),
    'PStr' => PStr(offset, slot: named['slot'] == null ? null : int.parse(named['slot']!), optional: optional),
    'Bytes' => Bytes(offset, size: size, count: count, sized: sized, optional: optional),
    'Unknown' => Unknown(offset, size: size, sized: sized, optional: optional),
    'U16List' => U16List(offset, endian: endian, length: length, count: count, optional: optional),
    'U32List' => U32List(offset, endian: endian, length: length, count: count, optional: optional),
    'PackedWordList' => PackedWordList(offset, length: length, count: count, optional: optional),
    'PStrList' => PStrList(offset, length: length, count: count, optional: optional),
    'Entries' => Entries(offset, entryLayout(), length: length, count: count, optional: optional),
    'Struct' => Struct(offset, entryLayout(), optional: optional),
    _ => throw StateError('${decl.name}: unknown field class $ctor'),
  };
}

List<String> _splitArgs(String text) {
  final out = <String>[];
  var depth = 0;
  var start = 0;
  for (var i = 0; i < text.length; i++) {
    switch (text[i]) {
      case '(' || '[':
        depth++;
      case ')' || ']':
        depth--;
      case ',' when depth == 0:
        out.add(text.substring(start, i).trim());
        start = i + 1;
    }
  }
  final last = text.substring(start).trim();
  if (last.isNotEmpty) out.add(last);
  return out;
}

/// The `BlockTag` members naming each layout class, in enum order, as (member, tag) pairs.
Map<String, List<(String, String)>> _tagsByClass(File blockTag, Map<String, _LayoutClass> classes) {
  final source = blockTag.readAsStringSync();
  final start = source.indexOf('ByteLayout? _layoutOf(');
  final layouts = source.substring(start, source.indexOf('};', start));
  final classOf = <String, String>{};
  for (final m in RegExp(r'BlockTag\.(\w+) => (\w+)\.(\w+),').allMatches(layouts)) {
    final className = m.group(3) == 'layout' ? m.group(2)! : '${m.group(2)}.${m.group(3)}';
    if (!classes.containsKey(className)) throw StateError('BlockTag.${m.group(1)} names no layout class $className');
    classOf[m.group(1)!] = className;
  }
  for (final forms in _blocksByTags) {
    for (final tag in forms.first.tags) {
      final member = _tagMember(tag);
      if (classOf.containsKey(member)) {
        throw StateError('BlockTag.$member has a layout in block_tag.dart and a declared one');
      }
      classOf[member] = forms.first.name;
    }
  }
  final out = <String, List<(String, String)>>{};
  for (final entry in _blockTags) {
    final className = classOf[entry.name];
    if (className != null) (out[className] ??= []).add((entry.name, entry.key! as String));
  }
  return out;
}

final List<Entry> _blockTags = catalogues.singleWhere((catalogue) => catalogue.name == 'BlockTag').entries;

String _tagMember(String tag) =>
    _blockTags.singleWhere((entry) => entry.key == tag, orElse: () => throw StateError('no BlockTag is `$tag`')).name;

List<String> _render(_LayoutClass c, Map<String, _LayoutClass> classes) {
  final rows = <(String offset, String size, String name, String type, String meaning)>[];
  var pos = const _Pos();
  for (final decl in c.fields) {
    final size = _sizeExpr(decl);
    rows.add((pos.render(decl.field), size, decl.shownName, decl.type, _meaning(decl)));
    if (decl.entryClass != null) {
      var at = const _Pos();
      for (final e in classes[decl.entryClass]!.fields) {
        final entrySize = _sizeExpr(e);
        rows.add(('  +${at.render(e.field)}', entrySize, e.shownName, e.type, _meaning(e)));
        at = at.after(entrySize);
      }
    }
    pos = decl.sizedName == null ? pos.after(size) : _Pos(0, [decl.sizedName!]);
  }
  final widths = _Widths(
    offset: rows.fold(_minOffsetWidth, (w, r) => r.$1.length > w ? r.$1.length : w),
    size: rows.fold(_minSizeWidth, (w, r) => r.$2.length > w ? r.$2.length : w),
    name: rows.fold(_minNameWidth, (w, r) => r.$3.length > w ? r.$3.length : w),
    type: rows.fold(_minTypeWidth, (w, r) => r.$4.length > w ? r.$4.length : w),
  );
  return [
    '${_head('offset', 'size', 'field', 'type', widths)}meaning',
    for (final r in rows) ..._wrapRow(r.$1, r.$2, r.$3, r.$4, r.$5, widths),
  ];
}

/// A byte position as a fixed part plus the count-sized runs before it, or unknowable once a
/// field of unknowable size precedes it.
final class _Pos {
  const _Pos([this.fixed = 0, this.terms = const [], this.known = true]);

  final int fixed;

  final List<String> terms;

  final bool known;

  /// The position of [field]: its declared offset while nothing symbolic precedes it.
  String render(Field field) {
    if (!known) return '…';
    if (terms.isEmpty) return '${field.offset}';
    return [if (fixed != 0) '$fixed', ...terms].join('+');
  }

  /// The position after a field of [size], as [_sizeExpr] spells it.
  _Pos after(String size) {
    if (!known || size == '…' || size == 'rest') return const _Pos(0, [], false);
    final n = int.tryParse(size);
    return n == null ? _Pos(fixed, [...terms, size]) : _Pos(fixed + n, terms);
  }
}

/// The size of a field as the diagram spells it: a number, `n·count` for a count-sized run,
/// `rest` to the end of the payload, `…` when only the data says.
String _sizeExpr(_FieldDecl decl) {
  final field = decl.field;
  if (field.size case final int size) return '$size';
  final count = decl.countName;
  if (decl.sizedName case final sized?) return '$sized-${field.offset}';
  return switch (field) {
    Bytes() when count != null => count,
    WordList(:final wordSize) when count != null => '$wordSize·$count',
    Entries(entry: ByteLayout(size: final int entrySize)) when count != null => '$entrySize·$count',
    Bytes() ||
    Unknown() ||
    WordList(length: null) ||
    PStrList(length: null) ||
    PackedWordList(length: null) ||
    Entries(length: null) when count == null => 'rest',
    _ => '…',
  };
}

/// The column widths of one table, sized to its longest offset, size, field name and type.
final class _Widths {
  const _Widths({required this.offset, required this.size, required this.name, required this.type});

  final int offset;

  final int size;

  final int name;

  final int type;
}

String _meaning(_FieldDecl decl) => decl.doc.isEmpty && decl.field is Unknown ? 'not decoded' : decl.doc;

String _head(String offset, String size, String name, String type, _Widths widths) =>
    '/// ${offset.padRight(widths.offset)} ${size.padRight(widths.size)} ${name.padRight(widths.name)} ${type.padRight(widths.type)} ';

List<String> _wrapRow(String offset, String size, String name, String type, String meaning, _Widths widths) {
  final head = _head(offset, size, name, type, widths);
  final indent = head.length;
  final words = meaning.split(' ');
  final lines = <String>[];
  var line = StringBuffer(head);
  var lineHasWord = false;
  for (final word in words) {
    if (lineHasWord && line.length + 1 + word.length > _lineWidth) {
      lines.add(line.toString().trimRight());
      line = StringBuffer('///'.padRight(indent));
      lineHasWord = false;
    }
    if (lineHasWord) line.write(' ');
    line.write(word);
    lineHasWord = true;
  }
  lines.add(line.toString().trimRight());
  return lines;
}

String _docsSource(Map<String, List<(String, String)>> tagsOf, Map<String, _LayoutClass> classes) {
  final out = StringBuffer('''
// Generated by tool/gen_block_docs.dart from the layout classes' doc comments; do not edit.

import '../block_tag.dart';
import '../byte_layout.dart';

''');
  final tagRows = <String>[];
  for (final MapEntry(key: className, value: tags) in tagsOf.entries) {
    final camel = className.replaceAllMapped(RegExp(r'\.(\w)'), (m) => m.group(1)!.toUpperCase());
    final listName = '_${camel[0].toLowerCase()}${camel.substring(1)}';
    out.writeln('const $listName = <FieldDoc>[');
    for (final decl in classes[className]!.fields) {
      out.writeln('  ${_fieldDoc(decl, classes, '  ')},');
    }
    out.writeln('];\n');
    for (final (member, _) in tags) {
      tagRows.add('  BlockTag.$member: $listName,');
    }
  }
  out.writeln('/// The name, type and doc comment of each field of every layout a [BlockTag] has, in layout order.');
  out.writeln('const Map<BlockTag, List<FieldDoc>> blockFieldDocs = {');
  tagRows.forEach(out.writeln);
  out.writeln('};');
  return out.toString();
}

String _fieldDoc(_FieldDecl decl, Map<String, _LayoutClass> classes, String indent) {
  final head = "FieldDoc(${_quote(decl.shownName)}, ${_quote(decl.type)}, ${_quote(_meaning(decl))}";
  if (decl.entryClass == null) return '$head)';
  final entry = [for (final e in classes[decl.entryClass]!.fields) '$indent  ${_fieldDoc(e, classes, '$indent  ')},'];
  return '$head, [\n${entry.join('\n')}\n$indent])';
}

String _quote(String text) => "'${text.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$')}'";

const _floatSize = 4;
const _pascalLengthSize = 1;
const _proseWidth = 100;

int _minSize(schema.Fld field) => switch (field) {
  schema.Int(:final word) => word.size,
  schema.VersionWord() => schema.Word.u32.size,
  schema.Float() => _floatSize,
  schema.Const(:final value) => value.length,
  schema.Bytes(:final extent) || schema.Unknown(:final extent) => extent.length ?? 0,
  schema.Words(:final word, :final extent) => (extent.length ?? 0) * word.size,
  schema.PStr(:final slot) => slot ?? _pascalLengthSize,
  schema.PStrs(:final extent) => (extent.length ?? 0) * _pascalLengthSize,
  schema.Records(:final record, :final extent) => (extent.length ?? 0) * _minSizeOf(record.fields),
  schema.Variant() => schema.Word.u32.size,
  schema.Types() => 0,
};

int _minSizeOf(Iterable<schema.Fld> fields) => fields.fold(0, (sum, field) => sum + _minSize(field));

bool _isFixed(schema.Fld field) => switch (field) {
  schema.Int() || schema.VersionWord() || schema.Float() || schema.Const() || schema.PStr(slot: _?) => true,
  schema.Bytes(:final extent) || schema.Unknown(:final extent) || schema.Words(:final extent) => extent.length != null,
  schema.PStr() || schema.PStrs() || schema.Variant() || schema.Types() => false,
  schema.Records(:final record, :final extent) => extent.length != null && record.fields.every(_isFixed),
};

schema.Extent? _extentOf(schema.Fld field) => switch (field) {
  schema.Bytes(:final extent) ||
  schema.Unknown(:final extent) ||
  schema.Words(:final extent) ||
  schema.PStrs(:final extent) ||
  schema.Records(:final extent) => extent,
  schema.Int() ||
  schema.VersionWord() ||
  schema.Float() ||
  schema.Const() ||
  schema.PStr() ||
  schema.Variant() ||
  schema.Types() => null,
};

void _validate(String owner, List<schema.Fld> fields, {required bool top}) {
  final names = <String>{};
  var optional = false, rest = false;
  for (final field in fields) {
    final where = '$owner.${field.name}';
    if (!names.add(field.name)) throw StateError('$where is declared twice');
    if (rest) throw StateError('$where follows a field that runs to the end of the body');
    if (field.optional) {
      if (!top) throw StateError('$where: only a field of a block may be optional');
      optional = true;
    } else if (optional) {
      throw StateError('$where: a required field follows an optional one');
    }
    final extent = _extentOf(field);
    if (extent?.count case final count?) {
      final counter = fields.takeWhile((f) => f != field).where((f) => f.name == count).firstOrNull;
      if (counter is! schema.Int) throw StateError('$where: the count `$count` is not an integer field before it');
    }
    if (extent?.run case final run?) {
      final located = fields.takeWhile((f) => f != field).where((f) => f.name == run).firstOrNull;
      if (field is! schema.PStrs ||
          located is! schema.Records ||
          located.extent.count == null ||
          !located.record.fields.every(_isFixed) ||
          located.record.fields.where((f) => f.name == extent!.offset).firstOrNull is! schema.Int) {
        throw StateError(
          '$where: strings are located by an integer field of a counted run of fixed records before them',
        );
      }
    }
    if (extent?.until case final until?) {
      final member = extent!.lastMember?.split('.');
      final listed =
          member != null &&
          member.length == 2 &&
          catalogues.any(
            (catalogue) =>
                catalogue.name == member.first &&
                catalogue.form == KeyForm.code &&
                catalogue.entries.any((entry) => entry.name == member.last),
          );
      if (field is! schema.Records ||
          field.record.fields.where((f) => f.name == until).firstOrNull is! schema.Int ||
          !(listed || extent.last?.length == schema.Word.u32.size)) {
        throw StateError(
          '$where: a run ends at the record whose integer field holds a four-character code or a catalogued code',
        );
      }
    }
    if (extent?.sized case final sized?) {
      final holder = fields.takeWhile((f) => f != field).where((f) => f.name == sized).firstOrNull;
      if (holder is! schema.Int ||
          !fields.takeWhile((f) => f != field).every(_isFixed) ||
          field is! schema.Bytes && field is! schema.Unknown) {
        throw StateError('$where: bytes run to the end a length field among the fixed fields before them states');
      }
    }
    rest = extent != null && extent.isRest;
    if (field is schema.Types && (!top || fields.length != 1)) {
      throw StateError('$where: the type decoder takes the whole body of a block');
    }
    if (field.optional && !rest && !_isFixed(field)) throw StateError('$where: an optional field has a fixed size');
    if ((field is schema.Variant || !top && _isPlacedRun(field)) && field != fields.last) {
      throw StateError('$where: a framed variant, or a run of elements the data sizes, ends its record');
    }
    if (field is schema.Variant && top) throw StateError('$where: a framed variant is a field of a record');
    if (field case schema.Records(:final record)) {
      if (_minSizeOf(record.fields) == 0) throw StateError('$where: a record takes at least one byte');
      _validate(record.name, record.fields, top: false);
    }
    if (field case schema.Int(:final equals, :final repeats, :final product)) {
      final before = fields.takeWhile((f) => f != field);
      if (equals != null && (field.of != null || field.flags != null)) {
        throw StateError('$where holds one value or the values of a catalogue, not both');
      }
      for (final name in [?repeats, ...?product?.factors]) {
        if (before.where((f) => f.name == name).firstOrNull is! schema.Int) {
          throw StateError('$where: `$name` is not an integer field before it');
        }
      }
    }
    if (field case schema.Int(:final of, :final flags)) {
      if (of != null && flags != null) throw StateError('$where names its values or its bits, not both');
      for (final (name, form) in [(of, KeyForm.code), (flags, KeyForm.bit)]) {
        if (name == null) continue;
        final catalogue = catalogues.where((catalogue) => catalogue.name == name).firstOrNull;
        if (catalogue?.form != form) throw StateError('$where: `$name` is not a catalogue of ${form.name}s');
        if (field.optional || field.access == schema.Access.none) {
          throw StateError('$where: a field read through a catalogue is required and readable');
        }
      }
    }
    if (field case schema.Words(:final word) when word != schema.Word.u16 && word != schema.Word.u32) {
      throw StateError('$where: a run of ${word.name} has no Dart field');
    }
  }
}

schema.Records _runOf(schema.Extent extent, List<schema.Fld> fields) =>
    fields.whereType<schema.Records>().singleWhere((run) => run.name == extent.run);

String _initializer(schema.Fld field, int offset, List<schema.Fld> fields) {
  final args = <String>['$offset'];
  void extent(schema.Extent extent, String fixed) {
    if (extent.length case final length?) args.add('$fixed: $length');
    if (extent.count case final count?) args.add('count: _$count');
    if (extent.sized case final sized?) args.add('sized: _$sized');
    if (extent.run != null) args.add('count: _${_runOf(extent, fields).extent.count}');
  }

  final String ctor;
  switch (field) {
    case schema.Int(:final word, :final little):
      if (little && word.hasEndian) args.add('endian: Endian.little');
      ctor = word.dartField;
    case schema.VersionWord():
      ctor = schema.Word.u32.dartField;
    case schema.Float(:final little):
      if (little) args.add('endian: Endian.little');
      ctor = 'F32';
    case schema.Const(:final value):
      args.add('size: ${value.length}');
      ctor = 'Bytes';
    case schema.Bytes():
      extent(field.extent, 'size');
      ctor = 'Bytes';
    case schema.Unknown():
      if (field.extent.count != null) throw StateError('${field.name}: an undecoded run has a size or runs to the end');
      extent(field.extent, 'size');
      ctor = 'Unknown';
    case schema.Words(:final word, :final little):
      if (little) args.add('endian: Endian.little');
      extent(field.extent, 'length');
      ctor = '${word.dartField}List';
    case schema.PStr(:final slot):
      if (slot != null) args.add('slot: $slot');
      ctor = 'PStr';
    case schema.PStrs():
      extent(field.extent, 'length');
      ctor = 'PStrList';
    case schema.Records(:final record):
      args.add('${record.name}.layout');
      extent(field.extent, 'length');
      ctor = 'Entries';
    case schema.Variant():
      ctor = 'Bytes';
    case schema.Types():
      args.add('ViTypePool.layout');
      ctor = 'Struct';
  }
  if (field.optional) args.add('optional: true');
  return '$ctor(${args.join(', ')})';
}

int _offsetOf(List<schema.Fld> fields, schema.Fld field) => _minSizeOf(fields.takeWhile((f) => f != field));

_LayoutClass _declaredClass(String name, List<schema.Fld> fields) {
  final decls = [
    for (final field in fields)
      _FieldDecl('_${field.name}', _docText([field.doc]), _initializer(field, _offsetOf(fields, field), fields)),
  ];
  return _LayoutClass(name, decls, [for (final decl in decls) decl.name]);
}

Iterable<schema.Rec> _recordsOf(List<schema.Fld> fields) sync* {
  for (final field in fields) {
    if (field case schema.Records(:final record)) {
      yield* _recordsOf(record.fields);
      yield record;
    }
  }
}

List<schema.Rec> get _declaredRecords {
  final seen = <String, schema.Rec>{};
  for (final block in schema.blocks) {
    for (final record in _recordsOf(block.fields)) {
      final known = seen[record.name];
      if (known != null && !identical(known, record)) throw StateError('${record.name} is declared twice');
      seen[record.name] = record;
    }
  }
  for (final record in schema.located) {
    if (seen.containsKey(record.name)) throw StateError('${record.name} is declared twice');
    seen[record.name] = record;
  }
  return seen.values.toList();
}

final List<List<schema.Block>> _blocksByTags = () {
  final byTags = <String, List<schema.Block>>{};
  for (final block in schema.blocks) {
    (byTags[block.tags.join(' ')] ??= []).add(block);
  }
  final tagged = <String>{};
  for (final forms in byTags.values) {
    for (final tag in forms.first.tags) {
      if (!tagged.add(tag)) throw StateError('`$tag` is declared by blocks with different tag lists');
    }
    final family = forms.first.family;
    if (family == null && forms.length != 1) {
      throw StateError('${forms.first.name}: the forms of a tag name one family');
    }
    for (final block in forms) {
      if (block.family != family) throw StateError('${block.name}: the forms of a tag name one family');
      if ((block.form == null) != (block == forms.last)) {
        throw StateError('${block.name}: every form of a tag but the last states when it applies');
      }
      if (block.form case schema.LengthField(:final field)) {
        final holder = block.fields.takeWhile((f) => f.name != field);
        if (holder.length == block.fields.length ||
            !holder.every(_isFixed) ||
            block.fields[holder.length] is! schema.Int) {
          throw StateError('${block.name}: `$field` is not an integer field at a fixed offset');
        }
      }
    }
  }
  return byTags.values.toList();
}();

final Map<String, List<schema.Block>> _families = () {
  final families = <String, List<schema.Block>>{};
  for (final block in schema.blocks) {
    if (block.family case final family?) (families[family] ??= []).add(block);
  }
  return families;
}();

List<_LayoutClass> _declaredClasses() {
  for (final block in schema.blocks) {
    _validate(block.name, block.fields, top: true);
  }
  return [
    for (final record in _declaredRecords) _declaredClass(record.name, record.fields),
    for (final block in schema.blocks) _declaredClass(block.name, block.fields),
  ];
}

List<String> _wrapDoc(String text, {String indent = ''}) {
  if (text.isEmpty) return const [];
  final lines = <String>[];
  for (final paragraph in text.split('\n\n')) {
    if (lines.isNotEmpty) lines.add('$indent///');
    for (final hardLine in paragraph.split('\n')) {
      var line = StringBuffer('$indent///');
      for (final word in hardLine.split(' ')) {
        if (line.length > indent.length + 3 && line.length + 1 + word.length > _proseWidth) {
          lines.add(line.toString());
          line = StringBuffer('$indent///');
        }
        line.write(' $word');
      }
      lines.add(line.toString());
    }
  }
  return lines;
}

String _singular(String name) => name.endsWith('s') ? name.substring(0, name.length - 1) : name;

bool _isPlacedRun(schema.Fld field) => switch (field) {
  schema.PStrs() => true,
  schema.Records(:final record) => !record.fields.every(_isFixed),
  _ => false,
};

({schema.Int offset, schema.PStrs strings})? _locatedIn(schema.Rec record) {
  for (final block in schema.blocks) {
    for (final field in block.fields) {
      if (field case schema.PStrs(extent: schema.Extent(run: _?, offset: final offset?))) {
        if (identical(_runOf(field.extent, block.fields).record, record)) {
          return (offset: record.fields.whereType<schema.Int>().singleWhere((f) => f.name == offset), strings: field);
        }
      }
    }
  }
  return null;
}

bool _holdsItems(schema.Rec record) => record.fields.any((field) => field is schema.Variant || _isPlacedRun(field));

String _itemSpan(schema.Rec record) {
  final terms = <String>['1'];
  for (final field in record.fields) {
    switch (field) {
      case schema.Variant():
        terms.add('1');
      case schema.Records(record: final nested, :final extent) when _isPlacedRun(field):
        final count = extent.count;
        if (count == null || nested.fields.any(_isPlacedRun)) {
          throw StateError(
            '${record.name}.${field.name}: a run inside a record is counted, of records that hold no run',
          );
        }
        terms.add('_$count.read(ByteData.sublistView(view, at)) * (${_itemSpan(nested)})');
      default:
    }
  }
  return terms.join(' + ');
}

void _itemRun(
  StringBuffer out,
  schema.Fld field,
  schema.Rec record, {
  required String owner,
  required String first,
  required String length,
  required String end,
}) {
  final at = owner == 'this' ? 'itemAt' : '$owner.itemAt';
  final view = owner == 'this' ? 'view' : '$owner.view';
  _wrapDoc(field.doc, indent: '  ').forEach(out.writeln);
  out
    ..writeln('  List<${record.name}> get ${field.as ?? field.name} {')
    ..writeln('    final out = <${record.name}>[];')
    ..writeln('    var item = $first;')
    ..writeln('    for (var i = 0, n = $length; i < n; i++) {')
    ..writeln('      final next = item + ${record.name}._span($view, $at(item));')
    ..writeln('      out.add(${record.name}._($owner, item, i + 1 < n ? $at(next) : $end));')
    ..writeln('      item = next;')
    ..writeln('    }')
    ..writeln('    return out;')
    ..writeln('  }\n');
}

void _layoutHolder(StringBuffer out, List<schema.Fld> fields) {
  for (final field in fields) {
    final initializer = _initializer(field, _offsetOf(fields, field), fields).replaceAll('count: _', 'count: ');
    _wrapDoc(field.doc, indent: '  ').forEach(out.writeln);
    out.writeln('  static const ${field.name} = $initializer;\n');
  }
  out.writeln('  static const layout = ByteLayout([${fields.map((field) => field.name).join(', ')}]);');
}

void _dartMembers(StringBuffer out, String owner, List<schema.Fld> fields, {required bool block}) {
  final firstVariable = fields.indexWhere((field) => !_isFixed(field));
  final slots = firstVariable < 0 ? 0 : fields.length - firstVariable - 1;
  String viewOf(schema.Fld field) {
    final index = fields.indexOf(field);
    if (firstVariable < 0 || index <= firstVariable) return 'view';
    if (!block) {
      final sized = [
        for (final before in fields.sublist(firstVariable, index))
          if (!_isFixed(before))
            switch (before) {
              schema.Bytes(extent: schema.Extent(:final count?)) => '_$count.read(view)',
              _ => throw StateError('$owner.${field.name}: a record places a field after counted bytes only'),
            },
      ];
      return 'ByteData.sublistView(view, ${sized.join(' + ')})';
    }
    if (field.optional) throw StateError('$owner.${field.name}: an optional field follows one the data sizes');
    if (_extentOf(field)?.count != null && field is! schema.Records && field is! schema.PStrs) {
      throw StateError('$owner.${field.name}: a counted run of bytes or words follows a field the data sizes');
    }
    return 'placed(_${field.name}, ${index - firstVariable - 1})';
  }

  final runs = block ? fields.where(_isPlacedRun).toList() : const <schema.Fld>[];
  bool ofItems(schema.Fld run) => run is schema.Records && _holdsItems(run.record);
  String endOf(schema.Fld run) =>
      run == fields.last ? 'view.lengthInBytes' : 'itemAt(${fields.indexOf(run) - firstVariable})';
  String lengthOf(schema.Fld run) => switch (_extentOf(run)!) {
    schema.Extent(:final length?) => '$length',
    schema.Extent(:final count?) => () {
      final counter = fields.firstWhere((field) => field.name == count);
      return '_$count.read(${viewOf(counter)})';
    }(),
    _ => 'itemCount - _${run.name}First',
  };
  for (final run in runs) {
    if (runs.takeWhile((other) => other != run).any(ofItems) || ofItems(run) && _extentOf(run)!.count == null) {
      throw StateError('$owner.${run.name}: a run of records that hold items is counted and the last run');
    }
    final read = switch (run) {
      schema.PStrs(:final indexed) || schema.Records(:final indexed) => indexed || run.access != schema.Access.none,
      _ => false,
    };
    if (!read) continue;
    final before = runs.takeWhile((other) => other != run).map((other) => ' + ${lengthOf(other)}').join();
    out.writeln('  int get _${run.name}First => $slots$before;\n');
  }
  for (final field in fields) {
    final name = field.as ?? field.name, at = '_${field.name}';
    void getter(String type) {
      if (field.access == schema.Access.none) return;
      _wrapDoc(field.doc, indent: '  ').forEach(out.writeln);
      final read = '$at.read(${viewOf(field)})';
      out.writeln(
        field.optional ? '  $type? get $name => $at.isIn(view) ? $read : null;\n' : '  $type get $name => $read;\n',
      );
    }

    void run(String type, String Function(String at) element) {
      final length = lengthOf(field);
      final indexed = switch (field) {
        schema.PStrs(:final indexed) || schema.Records(:final indexed) => indexed,
        _ => false,
      };
      if (indexed) {
        out.writeln('  int get length => $length;\n');
        _wrapDoc(field.doc, indent: '  ').forEach(out.writeln);
        final item =
            'itemAt($at'
            'First + RangeError.checkValidIndex(index, this, null, length))';
        out.writeln('  $type operator [](int index) => ${element(item)};\n');
      }
      if (field.access != schema.Access.none) {
        _wrapDoc(field.doc, indent: '  ').forEach(out.writeln);
        out.writeln(
          '  List<$type> get $name => [for (var i = 0; i < $length; i++) ${element('itemAt($at'
          'First + i)')}];\n',
        );
      }
    }

    switch (field) {
      case schema.Int(:final String of):
        _wrapDoc(field.doc, indent: '  ').forEach(out.writeln);
        out.writeln('  $of get $name => $of.fromCode($at.read(${viewOf(field)}))!;\n');
      case schema.Int(:final String flags):
        final word = '${_singular(name)}Word';
        _wrapDoc(field.doc, indent: '  ').forEach(out.writeln);
        out
          ..writeln('  int get $word => $at.read(${viewOf(field)});\n')
          ..writeln('  Set<$flags> get $name => {')
          ..writeln('    for (final flag in $flags.values)')
          ..writeln('      if ($word & flag.mask != 0) flag,')
          ..writeln('  };\n');
      case schema.Int():
        getter('int');
        if (field.access == schema.Access.write) {
          out.writeln('  set $name(int value) => $at.write(${viewOf(field)}, value);\n');
        }
      case schema.VersionWord():
        if (field.access == schema.Access.none) continue;
        _wrapDoc(field.doc, indent: '  ').forEach(out.writeln);
        out.writeln('  ViVersionWord get $name => ViVersionWord.at(${viewOf(field)}, $at.offset);\n');
      case schema.Float():
        getter('double');
      case schema.Const():
        break;
      case schema.Bytes() || schema.Unknown():
        getter('Uint8List');
      case schema.PStr():
        getter('String');
      case schema.Words(:final indexed):
        final view = viewOf(field);
        if (indexed) {
          out.writeln('  int get length => $at.lengthIn($view);\n');
          _wrapDoc(field.doc, indent: '  ').forEach(out.writeln);
          out.writeln(
            '  int operator [](int index) => $at.at($view, RangeError.checkValidIndex(index, this, null, length));\n',
          );
        } else if (field.access != schema.Access.none) {
          final one = _singular(name);
          out.writeln('  int get ${one}Count => $at.lengthIn($view);\n');
          _wrapDoc(field.doc, indent: '  ').forEach(out.writeln);
          out.writeln(
            '  int ${one}At(int index) => $at.at($view, RangeError.checkValidIndex(index, this, null, ${one}Count));\n',
          );
        }
      case schema.PStrs():
        run('String', (at) => 'PStr.readAt(view, $at)');
      case schema.Variant():
        if (field.access == schema.Access.none) continue;
        _wrapDoc(field.doc, indent: '  ').forEach(out.writeln);
        out.writeln('  Uint8List get $name => Uint8List.sublistView(_owner.view, _owner.itemAt(_item + 1), _end);\n');
      case schema.Types():
        _wrapDoc(field.doc, indent: '  ').forEach(out.writeln);
        out.writeln('  late final ViTypePool $name = ViTypePool.ofBlock(section);\n');
      case schema.Records(:final record, :final extent) when !block:
        if (field.access == schema.Access.none) continue;
        _itemRun(
          out,
          field,
          record,
          owner: '_owner',
          first: '_item + 1',
          length: '_${extent.count}.read(view)',
          end: '_end',
        );
      case schema.Records(:final record) when ofItems(field):
        if (field.access == schema.Access.none) continue;
        _itemRun(
          out,
          field,
          record,
          owner: 'this',
          first: '_${field.name}First',
          length: lengthOf(field),
          end: endOf(field),
        );
      case schema.Records(:final record, :final indexed) when _isPlacedRun(field):
        if (!indexed && field.access == schema.Access.none) continue;
        run(record.name, (at) => '${record.name}._(Uint8List.sublistView(view, $at))');
      case schema.Records(:final record, :final extent, :final indexed):
        final count = extent.count;
        if (count == null || viewOf(field) != 'view') {
          throw StateError('$owner.${field.name}: fixed records are a counted run at a fixed offset');
        }
        final owned = _locatedIn(record) == null ? '' : 'this, ';
        if (indexed) {
          out.writeln('  int get length => _$count.read(view);\n');
          _wrapDoc(field.doc, indent: '  ').forEach(out.writeln);
          out
            ..writeln('  ${record.name} operator [](int index) {')
            ..writeln(
              '    final at = $at.offset + ${record.name}.layout.size! * RangeError.checkValidIndex(index, this, null, length);',
            )
            ..writeln(
              '    return ${record.name}._(${owned}Uint8List.sublistView(view, at, at + ${record.name}.layout.size!));',
            )
            ..writeln('  }\n');
        } else if (field.access != schema.Access.none) {
          _wrapDoc(field.doc, indent: '  ').forEach(out.writeln);
          out
            ..writeln('  late final List<${record.name}> $name = List.unmodifiable([')
            ..writeln(
              '    for (var at = $at.offset, i = 0; i < _$count.read(view); i++, at += ${record.name}.layout.size!)',
            )
            ..writeln(
              '      ${record.name}._(${owned}Uint8List.sublistView(view, at, at + ${record.name}.layout.size!)),',
            )
            ..writeln('  ]);\n');
        }
    }
  }
  for (final field in fields) {
    out.writeln('  static const _${field.name} = ${_initializer(field, _offsetOf(fields, field), fields)};');
  }
  out.writeln('\n  static const layout = ByteLayout([${fields.map((field) => '_${field.name}').join(', ')}]);');
}

String _viewsSource(Map<String, _LayoutClass> classes) {
  final out = StringBuffer()
    ..writeln('// Generated by tool/gen_block_docs.dart from tool/block_schema.dart; do not edit.')
    ..writeln()
    ..writeln("import 'dart:typed_data';")
    ..writeln()
    ..writeln(
      [
        ...[
          '../block_view.dart',
          '../blocks/VCTP_type_pool.dart',
          '../blocks/vers_version.dart',
          '../byte_layout.dart',
          '../byte_record.dart',
          '../doc/vi_doc.dart',
          for (final block in schema.blocks) ?block.handView == null ? null : '../${block.handView}',
        ]..sort(),
        'catalogue.dart',
        'doc_tables.dart',
      ].map((path) => "import '$path';").join('\n'),
    );
  for (final record in schema.located) {
    out
      ..writeln()
      ..writeln(_wrapDoc(record.doc).join('\n'))
      ..writeln('///')
      ..writeln(_fenceOpen)
      ..writeln(_render(classes[record.name]!, classes).join('\n'))
      ..writeln(_fenceClose)
      ..writeln('abstract final class ${record.name} {');
    _layoutHolder(out, record.fields);
    out.writeln('}');
  }
  for (final record in _declaredRecords) {
    if (schema.located.contains(record)) continue;
    out.writeln();
    _wrapDoc(record.doc).forEach(out.writeln);
    out.writeln('final class ${record.name} extends ByteRecord {');
    if (_holdsItems(record)) {
      out
        ..writeln('  ${record.name}._(this._owner, this._item, this._end)')
        ..writeln('    : super.decoded(Uint8List.sublistView(_owner.view, _owner.itemAt(_item), _end));\n')
        ..writeln('  final BlockView _owner;\n')
        ..writeln('  final int _item;\n')
        ..writeln('  final int _end;\n')
        ..writeln('  static int _span(ByteData view, int at) => ${_itemSpan(record)};\n');
    } else if (_locatedIn(record) case (:final offset, :final strings)?) {
      final located = offset.as ?? offset.name;
      out
        ..writeln('  ${record.name}._(this._owner, super.bytes) : super.decoded();\n')
        ..writeln('  final BlockView _owner;\n');
      _wrapDoc(
        'The one of `${strings.name}` that [$located] locates, null without one.',
        indent: '  ',
      ).forEach(out.writeln);
      out.writeln(
        '  String? get ${_singular(strings.as ?? strings.name)} =>\n'
        '      $located == unlocatedOffset ? null : PStr.readAt(_owner.view, $located);\n',
      );
    } else {
      out.writeln('  ${record.name}._(super.bytes) : super.decoded();\n');
    }
    _dartMembers(out, record.name, record.fields, block: false);
    out.writeln('}');
  }
  for (final MapEntry(key: family, value: forms) in _families.entries) {
    final tagList = {for (final block in forms) ...block.tags};
    final tags = tagList.map((tag) => '`$tag`').join(' / ');
    final oneTag = forms.every((block) => block.tags.join(' ') == forms.first.tags.join(' '));
    final tag = 'BlockTag.${_tagMember(forms.first.tags.first)}';
    out
      ..writeln()
      ..writeln('/// $tags: the form the body of a section takes, ${forms.map((b) => '[${b.name}]').join(', ')}.')
      ..writeln('sealed class $family extends BlockView {')
      ..writeln('  $family._(super.layout, super.tag, super.bytes);\n')
      ..writeln('  $family._ofSection(super.layout, super.tag, super.section) : super.ofSection();\n');
    if (oneTag) {
      out
        ..writeln('  /// The view of [bytes] decoded as a loose `${forms.first.tags.first}` section.')
        ..writeln('  factory $family(Uint8List bytes) => $family.ofSection(ViSection.loose($tag.tag, bytes));\n');
    }
    out
      ..writeln('  /// The view of a parsed [section], in the form its body takes.')
      ..writeln('  factory $family.ofSection(ViSection section) =>')
      ..writeln('      switch (BlockLayout.of(section.doc.tables.blockDecode.layout[section.row])) {');
    for (final block in forms) {
      out.writeln('        BlockLayout.${block.layout} => ${block.name}.ofSection(section),');
    }
    out
      ..writeln("        _ => throw StateError('\${section.tag} is not one of $tags'),")
      ..writeln('      };')
      ..writeln('}');
  }
  for (final block in schema.blocks) {
    final tags = block.tags.map((tag) => '`$tag`').join(' / ');
    final names = 'BlockLayout.${block.layout}, BlockTag.${_tagMember(block.tags.first)}';
    final base = block.family ?? 'BlockView';
    final loose = block.family == null ? 'super' : 'super._';
    final parsed = block.family == null ? 'super.ofSection' : 'super._ofSection';
    out
      ..writeln()
      ..writeln('/// $tags - ${block.title}: [${block.name}]')
      ..writeln('///')
      ..writeln(_wrapDoc(block.doc).join('\n'))
      ..writeln('///')
      ..writeln(_fenceOpen)
      ..writeln(_render(classes[block.name]!, classes).join('\n'))
      ..writeln(_fenceClose);
    if (block.handView != null) {
      out.writeln('abstract final class ${block.name}Layout {');
      _layoutHolder(out, block.fields);
      out.writeln('}');
      continue;
    }
    out
      ..writeln('final class ${block.name} extends $base {')
      ..writeln('  /// The view of [bytes] decoded as a loose `${block.tags.first}` section.')
      ..writeln('  ${block.name}(Uint8List bytes) : $loose($names, bytes);\n')
      ..writeln('  /// The view of a parsed [section].')
      ..writeln('  ${block.name}.ofSection(ViSection section) : $parsed($names, section);\n');
    _dartMembers(out, block.name, block.fields, block: true);
    out.writeln('}');
  }
  void registry(String doc, String signature, String member) {
    out
      ..writeln('\n/// $doc')
      ..writeln('$signature => switch (tag) {');
    for (final forms in _blocksByTags) {
      final hand = forms.first.handView != null && member == 'layout' ? 'Layout' : '';
      final owner = member == 'new' && forms.length > 1 ? forms.first.family! : '${forms.first.name}$hand';
      for (final tag in forms.first.tags) {
        out.writeln('  BlockTag.${_tagMember(tag)} => $owner.$member,');
      }
    }
    out
      ..writeln('  _ => null,')
      ..writeln('};');
  }

  registry(
    'The decoder of each tag with a declared layout.',
    'ByteRecord Function(Uint8List)? declaredDecoderOf(BlockTag tag)',
    'new',
  );
  registry(
    'The byte layout of each tag with a declared layout.',
    'ByteLayout? declaredLayoutOf(BlockTag tag)',
    'layout',
  );
  return out.toString();
}

String _snakeCase(String name) =>
    name.replaceAllMapped(RegExp('(?<=[a-z0-9])[A-Z]'), (match) => '_${match[0]}').toLowerCase();

String _zigName(String className) => _snakeCase(className.startsWith('Vi') ? className.substring(2) : className);

String _zigExtent(schema.Extent extent, List<schema.Fld> fields) {
  if (extent.length case final length?) return '.{ .fixed = $length }';
  if (extent.count case final count?) return '.{ .counted = ${fields.indexWhere((f) => f.name == count)} }';
  if (extent.until case final until?) {
    final record = fields.whereType<schema.Records>().singleWhere((run) => identical(run.extent, extent)).record;
    final last = switch (extent.lastMember?.split('.')) {
      [final catalogue, final member] => '@backingInt(catalogue.$catalogue.${_snakeCase(member)})',
      _ => 'blocks.fourCc(${_zigBytes(extent.last!.codeUnits)})',
    };
    return '.{ .until = .{ .field = ${record.fields.indexWhere((f) => f.name == until)}, .last = $last } }';
  }
  if (extent.sized case final sized?) return '.{ .sized = ${fields.indexWhere((f) => f.name == sized)} }';
  if (extent.offset case final offset?) {
    final run = _runOf(extent, fields);
    return '.{ .located = .{ .run = ${fields.indexOf(run)}, '
        '.offset = ${run.record.fields.indexWhere((f) => f.name == offset)} } }';
  }
  return '.rest';
}

String _zigBytes(List<int> bytes) {
  const printableFirst = 0x20, printableLast = 0x7e;
  final text = bytes.map((byte) {
    final char = String.fromCharCode(byte);
    final plain = byte >= printableFirst && byte <= printableLast && char != '"' && char != r'\';
    return plain ? char : '\\x${byte.toRadixString(16).padLeft(2, '0')}';
  }).join();
  return '"$text"';
}

String _zigScalar(schema.Word word, bool little) => '.{ .word = .${word.name}${little ? ', .endian = .little' : ''} }';

String _zigKind(schema.Fld field, List<schema.Fld> fields) => switch (field) {
  schema.Int(:final word, :final little) => '.{ .int = ${_zigScalar(word, little)} }',
  schema.VersionWord() => '.version',
  schema.Float(:final little) => '.{ .float = .${little ? 'little' : 'big'} }',
  schema.Const(:final value) => '.{ .constant = ${_zigBytes(value)} }',
  schema.Bytes(:final extent) => '.{ .bytes = ${_zigExtent(extent, fields)} }',
  schema.Unknown(:final extent, :final lead) =>
    '.{ .unknown = .{ .extent = ${_zigExtent(extent, fields)}${lead == null ? '' : ', .lead = $lead'} } }',
  schema.Words(:final word, :final little, :final extent, :final rising, :final stride) =>
    '.{ .words = .{ .scalar = ${_zigScalar(word, little)}, .extent = ${_zigExtent(extent, fields)}'
        '${rising ? ', .rising = true' : ''}${stride == 1 ? '' : ', .stride = $stride'} } }',
  schema.PStr(:final int slot) => '.{ .slot_pstr = $slot }',
  schema.PStr() => '.pstr',
  schema.PStrs(:final extent) => '.{ .pstrs = ${_zigExtent(extent, fields)} }',
  schema.Records(:final record, :final extent) =>
    '.{ .records = .{ .fields = &${_zigName(record.name)}, .extent = ${_zigExtent(extent, fields)} } }',
  schema.Variant(bareFrom: (final bareMajor, final bareMinor), lengthPrefixedFrom: (final major, final minor)) =>
    '.{ .variant = .{ .bare_from = .{ .major = $bareMajor, .minor = $bareMinor }, '
        '.length_prefixed_from = .{ .major = $major, .minor = $minor } } }',
  schema.Types(pooledFrom: (final major, final minor), :final topLevel) =>
    '.{ .types = .{ .pooled_from = .{ .major = $major, .minor = $minor }, .top_level = $topLevel } }',
};

String _zigForm(schema.Block block) => switch (block.form!) {
  schema.BodyLength(:final length) => 'body.len == $length',
  schema.LengthField(:final field) => () {
    final holder = block.fields.firstWhere((f) => f.name == field) as schema.Int;
    return 'blocks.holdsLength(${_zigScalar(holder.word, holder.little)}, body, ${_offsetOf(block.fields, holder)})';
  }(),
  schema.SignatureAt(:final offset, :final bytes) => 'blocks.holdsBytes(body, $offset, ${_zigBytes(bytes)})',
};

void _zigFields(StringBuffer out, String name, List<schema.Fld> fields) {
  out.writeln('pub const $name = [_]Field{');
  for (final field in fields) {
    final optional = field.optional && _isFixed(field) ? ', .optional = true' : '';
    int indexOf(String name) => fields.indexWhere((f) => f.name == name);
    final of = switch (field) {
      schema.Int(:final String of) => ', .of = blocks.codesOf(catalogue.$of)',
      schema.Int(:final int equals) => ', .of = &.{$equals}',
      _ => '',
    };
    final agrees = switch (field) {
      schema.Int(:final String repeats) => ', .repeats = ${indexOf(repeats)}',
      schema.Int(:final schema.Product product) =>
        ', .product = .{ .factors = &.{ ${product.factors.map(indexOf).join(', ')} }, .over = ${product.over} }',
      schema.Int(spansRest: true) => ', .spans_rest = true',
      schema.Int(:final int multipleOf) => ', .multiple_of = $multipleOf',
      schema.Bytes(:final schema.ZeroFill zeroFill) =>
        ', .zero_fill = .{ .from = ${indexOf(zeroFill.from)}, .unit = ${zeroFill.unit} }',
      _ => '',
    };
    out.writeln(
      '    .{ .name = "${_snakeCase(field.name)}", .kind = ${_zigKind(field, fields)}$optional$of$agrees },',
    );
  }
  out.writeln('};\n');
}

String _layoutsZig() {
  final records = _declaredRecords;
  final most = [
    for (final record in records) record.fields.length,
    for (final block in schema.blocks) block.fields.length,
  ].fold(0, (most, length) => length > most ? length : most);
  final out = StringBuffer()
    ..writeln('// Generated by tool/gen_block_docs.dart from tool/block_schema.dart; do not edit.')
    ..writeln('const blocks = @import("blocks.zig");')
    ..writeln('const catalogue = @import("catalogue.zig");')
    ..writeln('const t = @import("tables.zig");')
    ..writeln('const Field = blocks.Field;')
    ..writeln('const Tag = catalogue.BlockTag;')
    ..writeln()
    ..writeln('pub const max_fields = $most;')
    ..writeln();
  for (final record in records) {
    _zigFields(out, _zigName(record.name), record.fields);
  }
  for (final block in schema.blocks) {
    _zigFields(out, _zigName(block.name), block.fields);
  }
  out
    ..writeln('pub fn fieldsOf(layout: t.BlockLayout) []const Field {')
    ..writeln('    return switch (layout) {')
    ..writeln('        .none => &.{},');
  for (final block in schema.blocks) {
    out.writeln('        .${_zigName(block.name)} => &${_zigName(block.name)},');
  }
  out
    ..writeln('    };')
    ..writeln('}\n')
    ..writeln('pub fn layoutOf(tag: u32, body: []const u8) t.BlockLayout {')
    ..writeln('    return switch (tag) {');
  for (final forms in _blocksByTags) {
    final tags = forms.first.tags.map((tag) => '@backingInt(Tag.${_tagMember(tag)})').join(', ');
    final chosen = [
      for (final block in forms)
        block.form == null ? '.${_zigName(block.name)}' : 'if (${_zigForm(block)}) .${_zigName(block.name)}',
    ].join(' else ');
    out.writeln('        $tags => $chosen,');
  }
  out
    ..writeln('        else => .none,')
    ..writeln('    };')
    ..writeln('}');
  return out.toString();
}
