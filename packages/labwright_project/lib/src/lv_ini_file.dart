import 'dart:convert';
import 'dart:typed_data';

/// `key = "value"`. A key may end in a `[Type]` tag, and a long value continues over keys suffixed
/// ` Line0001`, ` Line0002`, ….
final class LvIniEntry {
  const LvIniEntry(this.key, this.value);
  final String key, value;
}

/// `[name]` and its entries.
final class LvIniSection {
  const LvIniSection(this.name, [this.entries = const []]);
  final String name;
  final List<LvIniEntry> entries;
}

/// A project's settings file beside it: `.lvlps` (window positions and build caches) or `.aliases`
/// (target addresses). Bytes are read as Latin-1.
final class LvIniFile {
  const LvIniFile(this.sections);
  factory LvIniFile.parse(Uint8List bytes) {
    final sections = <LvIniSection>[];
    for (final line in latin1.decode(bytes).split(_lineBreak)) {
      if (line.isEmpty) continue;
      if (_section.firstMatch(line) case final m?) {
        sections.add(LvIniSection(m[1]!, []));
      } else if (_entry.firstMatch(line) case final m? when sections.isNotEmpty) {
        sections.last.entries.add(LvIniEntry(m[1]!, m[2]!));
      } else {
        throw FormatException('not a section or an entry in one: $line');
      }
    }
    return LvIniFile(sections);
  }
  static final _lineBreak = RegExp('\r?\n');
  static final _section = RegExp(r'^\[(.*)\]$');
  static final _entry = RegExp(r'^(.+?) ?= ?"([^"]*)"$');
  static final _continuation = RegExp(r'^ Line\d{4}$');
  final List<LvIniSection> sections;

  /// The value of [key] in [section], joined from its continuation lines when it has them.
  String? value(String section, String key) {
    final parts = <String>[];
    for (final s in sections.where((s) => s.name == section)) {
      for (final entry in s.entries) {
        if (entry.key == key) return entry.value;
        if (entry.key.startsWith(key) && _continuation.hasMatch(entry.key.substring(key.length))) {
          parts.add(entry.value);
        }
      }
    }
    return parts.isEmpty ? null : parts.join();
  }

  /// The file with line feeds and a blank line between sections.
  Uint8List toBytes() => latin1.encode(
    sections.map((s) => ['[${s.name}]\n', for (final e in s.entries) '${e.key} = "${e.value}"\n'].join()).join('\n'),
  );
}
