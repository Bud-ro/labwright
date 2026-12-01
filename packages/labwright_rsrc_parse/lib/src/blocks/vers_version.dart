import 'dart:typed_data';

import '../generated/block_views.dart';

/// The numeric version packed into the first four bytes of `vers` and `LVSR`.
class ViVersionWord {
  const ViVersionWord({
    required this.major,
    required this.minor,
    required this.patch,
    required this.stage,
    required this.build,
  });

  /// The version word at [offset] of [view].
  factory ViVersionWord.at(ByteData view, int offset) {
    assert(offset + 4 <= view.lengthInBytes, 'a version word is four bytes');
    final b0 = view.getUint8(offset);
    final b1 = view.getUint8(offset + 1);
    return ViVersionWord(
      major: (b0 >> 4) * 10 + (b0 & 0x0f),
      minor: b1 >> 4,
      patch: b1 & 0x0f,
      stage: view.getUint8(offset + 2),
      build: view.getUint8(offset + 3),
    );
  }

  final int major;

  final int minor;

  final int patch;

  /// Release stage byte, named by [releaseStage] when it is one LabVIEW uses.
  final int stage;

  ViVersionStage? get releaseStage => ViVersionStage.of(stage);

  final int build;

  String get version => patch == 0 ? '$major.$minor' : '$major.$minor.$patch';

  int get word => (major ~/ 10) << 28 | (major % 10) << 24 | minor << 20 | patch << 16 | stage << 8 | build;

  /// Whether this version is [major].[minor] or later.
  bool isAtLeast(int major, int minor) => this.major > major || this.major == major && this.minor >= minor;
}

/// The release stage a version word's stage byte names; the corpus is all [release] but for
/// one [beta] and a few saves with `0x82`.
enum ViVersionStage {
  development(0x20),

  alpha(0x40),

  beta(0x60),

  release(0x80);

  const ViVersionStage(this.code);

  final int code;

  static ViVersionStage? of(int code) {
    for (final stage in values) {
      if (stage.code == code) return stage;
    }
    return null;
  }
}

extension ViVersBlockWord on ViVersBlock {
  ViVersionWord get versionWord => ViVersionWord.at(view, ViVersBlock.layout.fields.first.offset);
}
