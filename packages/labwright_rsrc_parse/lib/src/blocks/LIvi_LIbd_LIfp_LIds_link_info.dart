/// `LIvi` / `LIbd` / `LIfp` / `LIds` - Link Info: [ViLinkInfo]
///
/// The resources the VI, its block diagram, front panel and data space link to, each an entry
/// whose grammar depends on its four-character kind and on the saving LabVIEW version. A VI
/// saved inside a library before LabVIEW 14 puts its own qualified name between the root kind
/// and the entry count, the [ViLinkInfo.libraryLayout] form. Entries carry no length of their
/// own, so an entry whose kind the grammar does not know ends the walk and the rest of the
/// region up to the terminator is retained as one [ViLinkEntryUnwalked]. The grammar is
/// `native/zig/src/links.zig`; a parse walks every section into the `link_info` and
/// `link_entry` tables, which this view reads.
///
/// ```text
/// LIvi / LIfp / LIbd / LIds:
/// offset  size  field      type                      meaning
/// 0       2     version    u16                       Link-info format version, 1.
/// 2       4     rootKind   4cc                       The linking resource: LVIN, or LVCC in a control, BDHP,
///                                                    FPHP or VIDS.
/// 6       4     entryCount u32                       Number of entries.
/// 10      …     entries    LinkInfoEntry[entryCount]
///   +0    2     version    u16                       Entry format version, 2.
///   +2    4     kind       4cc                       Link kind such as IUVI (sub-VI) or VILB (library).
///   +6    rest  body       u8[]                      Grammar per kind and saving version.
/// …       2     terminator u16                       Always 3, the last two bytes of the payload.
/// ViLinkInfo.libraryLayout:
/// offset  size        field         type                      meaning
/// 0       2           version       u16                       Link-info format version, 1.
/// 2       4           rootKind      4cc                       The linking resource: LVIN, or LVCC in a
///                                                             control, BDHP, FPHP or VIDS.
/// 6       …           qualifiedName pstr                      The VI's library-qualified name, padded to an
///                                                             even length.
/// …       2           wordCount     u16                       After the padded name; role TODO.
/// …       2·wordCount words         u16[wordCount]            Words whose role is TODO; the entry count
///                                                             follows them.
/// …       4           entryCount    u32                       Number of entries.
/// …       …           entries       LinkInfoEntry[entryCount]
///   +0    2           version       u16                       Entry format version, 2.
///   +2    4           kind          4cc                       Link kind such as IUVI (sub-VI) or VILB
///                                                             (library).
///   +6    rest        body          u8[]                      Grammar per kind and saving version.
/// …       2           terminator    u16                       Always 3, the last two bytes of the payload.
/// ```
library;

import 'dart:typed_data';

import '../byte_layout.dart';
import '../byte_record.dart';
import '../container.dart' show fourCcText;
import '../doc/vi_doc.dart';
import '../generated/catalogue.dart';
import '../generated/doc_tables.dart';
import '../pth0.dart';
import '../viparse.dart' show ViFormatException;
import 'vers_version.dart';

/// One link entry.
abstract final class LinkInfoEntry {
  static const version = U16(0); // Entry format version, 2.
  static const kind = FourCc(2); // Link kind such as IUVI (sub-VI) or VILB (library).
  static const body = Bytes(6); // Grammar per kind and saving version.

  static const layout = ByteLayout([version, kind, body]);
}

/// One entry of a [ViLinkInfo].
sealed class ViLinkEntry {
  const ViLinkEntry(this.offset, this.end);

  final int offset;

  final int end;
}

/// An entry the grammar walked: [kind] at `offset + 2`, body to [end].
final class ViLinkEntryFramed extends ViLinkEntry {
  const ViLinkEntryFramed(
    super.offset,
    super.end,
    this.kind, {
    this.qualifiedName = const [],
    this.memberCode,
    this.memberName,
    this.path,
  });

  final String kind;

  /// The linked resource's library-qualified name, outermost first, such as
  /// `MB Master.lvlib`, `MB_Master.lvclass`, `Close Session.vi`; empty for an entry kind that
  /// names none. Of a kind that names a member ([LinkKind.namesMember]) it stops before the
  /// member: [memberCode] and [memberName] are its last component.
  final List<String> qualifiedName;

  final int? memberCode;

  final String? memberName;

  /// The linked resource's path record, relative to the VI's own directory when
  /// [ViPath.pathType] says so; null for an entry kind that carries none.
  final ViPath? path;
}

/// The entry region from an entry the grammar cannot walk up to the terminator.
final class ViLinkEntryUnwalked extends ViLinkEntry {
  const ViLinkEntryUnwalked(super.offset, super.end);
}

final class ViLinkInfo extends ByteRecord {
  /// The view of [bytes] decoded as a loose `LIvi` section of a file saved by [version].
  ViLinkInfo(Uint8List bytes, {ViVersionWord? version}) : this._(_loose(bytes, version), bytes);

  /// The view of a parsed [section], read by the version of its file.
  ViLinkInfo.ofSection(ViSection section) : this._(section, section.bytes);

  ViLinkInfo._(ViSection section, Uint8List bytes) : super.decoded(bytes) {
    final tables = section.doc.tables;
    final rows = tables.linkInfo;
    final row = rows.section.indexOf(section.row);
    if (row < 0) throw StateError('${section.tag} is not a link info');
    walk = LinkWalk.of(rows.walk[row]);
    if (walk == LinkWalk.short || walk == LinkWalk.unread) {
      throw ViFormatException('${section.tag}: ${walk.name}');
    }
    start = LinkStart.of(rows.start[row]);
    entriesOffset = rows.entriesAt[row];
    final links = tables.linkEntry;
    final first = rows.entriesFirst[row];
    entries = [
      for (var entry = first; entry < first + rows.entriesCount[row]; entry++) _framed(bytes, links, entry),
      if (walk != LinkWalk.walked) ViLinkEntryUnwalked(rows.undecodedAt[row], bytes.length - _terminator.size),
    ];
  }

  static ViLinkEntryFramed _framed(Uint8List bytes, LinkEntryTable links, int entry) {
    final kind = fourCcText(links.kind[entry]);
    final names = links.qualifiedNameAt[entry] == 0
        ? const <Uint8List>[]
        : _qualifiedNameAt(bytes, links.qualifiedNameAt[entry]);
    final member = (LinkKind.of(kind)?.namesMember ?? false) && names.isNotEmpty
        ? ByteData.sublistView(names.last)
        : null;
    final memberName = member == null ? '' : _memberName.read(member);
    return ViLinkEntryFramed(
      links.at[entry],
      links.end[entry],
      kind,
      qualifiedName: [
        for (final name in member == null ? names : names.take(names.length - 1)) String.fromCharCodes(name),
      ],
      memberCode: member == null ? null : _memberCode.read(member),
      memberName: memberName.isEmpty ? null : memberName,
      path: links.pathLen[entry] == 0
          ? null
          : ViPath.checked(
              Uint8List.sublistView(bytes, links.pathAt[entry], links.pathAt[entry] + links.pathLen[entry]),
            ),
    );
  }

  static const _memberCode = U8(0);
  static const _memberName = PStr(1);

  static ViSection _loose(Uint8List bytes, ViVersionWord? version) => ViDoc.loose([
    (tag: BlockTag.livi.tag, bytes: bytes),
    if (version != null) (tag: BlockTag.vers.tag, bytes: Uint8List(4)..buffer.asByteData().setUint32(0, version.word)),
  ]).sections.first;

  /// How far the entries were walked.
  late final LinkWalk walk;

  /// Which place of the first entry the walk took.
  late final LinkStart start;

  /// Where the entries start: after the count word, itself after the qualified name in the
  /// library form.
  late final int entriesOffset;

  late final List<ViLinkEntry> entries;

  /// Link-info format version, 1.
  int get version => _version.read(view);

  /// The linking resource: LVIN, or LVCC in a control, BDHP, FPHP or VIDS.
  String get rootKind => _rootKind.read(view);

  /// Number of entries.
  int get entryCount => view.getUint32(entriesOffset - _entryCount.size);

  /// Always 3, the last two bytes of the payload.
  int get terminator => view.getUint16(view.lengthInBytes - _terminator.size);

  bool get isWalked => entries.every((e) => e is ViLinkEntryFramed);

  // dart format off
  static const _version = U16(0);
  static const _rootKind = FourCc(2);
  static const _entryCount = U32(6);
  static const _entries = Entries(10, LinkInfoEntry.layout, count: _entryCount);
  static const _terminator = U16(0);
  static const _qualifiedName = PStr(6); // The VI's library-qualified name, padded to an even length.
  static const _wordCount = U16(7); // After the padded name; role TODO.
  static const _words = U16List(9, count: _wordCount); // Words whose role is TODO; the entry count follows them.

  static const layout = ByteLayout([_version, _rootKind, _entryCount, _entries, _terminator]);
  static const libraryLayout = ByteLayout([_version, _rootKind, _qualifiedName, _wordCount, _words, _entryCount, _entries, _terminator]);
  // dart format on
}

List<Uint8List> _qualifiedNameAt(Uint8List bytes, int at) {
  final count = ByteData.sublistView(bytes).getUint32(at);
  final names = <Uint8List>[];
  var pos = at + 4;
  for (var i = 0; i < count; i++) {
    final length = bytes[pos];
    names.add(Uint8List.sublistView(bytes, pos + 1, pos + 1 + length));
    pos += 1 + length;
  }
  return names;
}
