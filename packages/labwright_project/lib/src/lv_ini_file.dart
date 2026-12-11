import 'dart:convert';
import 'dart:typed_data';

import 'lv_library_file.dart';

/// One line of an [LvIniFile].
sealed class LvIniLine {
  const LvIniLine();
}

/// `[name]`.
final class LvIniSection extends LvIniLine {
  const LvIniSection(this.name);
  final String name;
}

/// `key = "value"`, or `key="value"` when not [spaced]. A key may end in a `[Type]` tag, and a
/// long value continues over keys suffixed ` Line0001`, ` Line0002`, ….
final class LvIniEntry extends LvIniLine {
  const LvIniEntry(this.key, this.value, {this.spaced = true});
  final String key, value;
  final bool spaced;
}

final class LvIniBlank extends LvIniLine {
  const LvIniBlank();
}

/// A project's settings file beside it: `.lvlps` (window positions and build caches) or `.aliases`
/// (target addresses). Bytes are read as Latin-1, so every file round-trips.
final class LvIniFile {
  const LvIniFile(this.lines, {this.lineEnding = LvLineEnding.crlf, this.finalLineBreak = true});
  factory LvIniFile.parse(Uint8List bytes) {
    final text = latin1.decode(bytes);
    final lineEnding = text.contains('\r\n') ? LvLineEnding.crlf : LvLineEnding.lf;
    final finalLineBreak = text.endsWith('\n');
    final body = finalLineBreak ? text.substring(0, text.length - lineEnding.text.length) : text;
    return LvIniFile(
      [
        if (body.isNotEmpty || finalLineBreak)
          for (final line in body.split(lineEnding.text)) _line(line),
      ],
      lineEnding: lineEnding,
      finalLineBreak: finalLineBreak,
    );
  }
  static final _section = RegExp(r'^\[(.*)\]$');
  static final _entry = RegExp(r'^(.+?)( = |=)"([^"]*)"$');
  static final _continuation = RegExp(r'^ Line\d{4}$');
  static LvIniLine _line(String line) {
    if (line.isEmpty) return const LvIniBlank();
    if (_section.firstMatch(line) case final m?) return LvIniSection(m[1]!);
    if (_entry.firstMatch(line) case final m?) return LvIniEntry(m[1]!, m[3]!, spaced: m[2] == ' = ');
    throw FormatException('not a section, entry or blank line: $line');
  }

  final List<LvIniLine> lines;
  final LvLineEnding lineEnding;
  final bool finalLineBreak;

  /// The value of [key] in [section], joined from its continuation lines when it has them.
  String? value(String section, String key) {
    String? current;
    final parts = <String>[];
    for (final line in lines) {
      switch (line) {
        case LvIniSection(:final name):
          current = name;
        case LvIniEntry(key: final k, :final value) when current == section:
          if (k == key) return value;
          if (k.startsWith(key) && _continuation.hasMatch(k.substring(key.length))) parts.add(value);
        default:
      }
    }
    return parts.isEmpty ? null : parts.join();
  }

  Uint8List toBytes() {
    final text = lines
        .map(
          (line) => switch (line) {
            LvIniSection(:final name) => '[$name]',
            LvIniEntry(:final key, :final value, :final spaced) => '$key${spaced ? ' = ' : '='}"$value"',
            LvIniBlank() => '',
          },
        )
        .join(lineEnding.text);
    return latin1.encode(finalLineBreak ? '$text${lineEnding.text}' : text);
  }
}
