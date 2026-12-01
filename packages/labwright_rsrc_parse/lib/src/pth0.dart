/// `PTH0` - Path: [ViPath]
///
/// A path class.
///
/// This is the main path class used in `.vi`'s, there are `PTH2` (and thus likely
/// an unseen PTH1) but they aren't as widely used. As of yet there are no models.
///
/// A PTH0 path can generally be one of a few things:
/// - A file system relative/absolute path
/// - A file system absolute path with a symbolic root (e.g. `<vilib>`, `<helpdir>`)
/// - An unset `<Not A Path>`
/// - A one component relative path to a .NET assembly or DLL (e.g. mscorlib or user32.dll)
/// - A URL (absolute path)
///
/// The byte layout is declared as `ViPath` in `tool/block_schema.dart` and held natively; this view
/// reads the components of bytes the library has checked.
///
/// The kind of path is determined by the [ViPathType] and the components: [ViPath.form] names
/// the five cases and [ViPath.text] spells each.
///
/// Path components are always devoid of separators, and '' is used for `..`. Paths start
/// at the `.vi` file, so filesystem relative paths will always start with a ''. Examples include:
/// - ["C", "Users", ...] => "C:\Users\..."
/// - ["", "Robot Global Data.vi"] => "Robot Global Data.vi", a sibling of the file
/// - ["http", "//www.example.com/doc"]
/// - `["<vilib>", "Utility", "file.llb", "Read From Spreadsheet File.vi"]` => `<vilib>\Utility\file.llb\Read From Spreadsheet File.vi`
///
/// No corpus path has the [ViPathType.unc] type.
library;

import 'dart:typed_data';

import 'byte_layout.dart';
import 'byte_record.dart';
import 'container.dart' show fourCcWord;
import 'doc/native_doc.dart' show checkBlockNative;
import 'generated/block_views.dart' show ViPathLayout;
import 'generated/catalogue.dart';
import 'generated/doc_tables.dart' show BlockFault;
import 'viparse.dart' show ViFormatException;

final int _pathTag = fourCcWord(BlockTag.hlpp.tag);

final class ViPath extends ByteRecord {
  ViPath(Uint8List bytes) : super.decoded(bytes) {
    final checked = checkBlockNative(_pathTag, bytes);
    if (checked.fault != BlockFault.none) {
      throw ViFormatException('PTH0: ${checked.fault.name} at ${checked.faultAt}');
    }
  }

  /// A view of bytes the library has already held to the declaration.
  ViPath.checked(super.bytes) : super.decoded();

  late final List<int> _componentOffsets = () {
    final offsets = List<int>.filled(ViPathLayout.componentCount.read(view), 0);
    var pos = ViPathLayout.components.offset;
    for (var i = 0; i < offsets.length; i++) {
      offsets[i] = pos;
      pos = PStr.endAt(view, pos);
    }
    return offsets;
  }();

  /// The [ViPathType] code.
  int get pathType => ViPathLayout.pathType.read(view);

  ViPathType get type => ViPathType.fromCode(pathType)!;

  /// What the components spell, decided from [type] and the components alone.
  ViPathForm get form {
    final c = components;
    switch (type) {
      case ViPathType.notAPath:
        return ViPathForm.notAPath;
      case ViPathType.unc:
        return ViPathForm.unc;
      case ViPathType.absolute:
        if (c.isEmpty) return ViPathForm.empty;
        if (c.length >= 2 && c[1].startsWith('//')) return ViPathForm.url;
        if (c.isNotEmpty && c.first.startsWith('<') && c.first.endsWith('>')) return ViPathForm.symbolic;
        return ViPathForm.absolute;
      case ViPathType.relative:
        if (c.isEmpty) return ViPathForm.empty;
        if (c.length == 1 && c.first == '<Not A Path>') return ViPathForm.notAPath;
        return c.first.isEmpty ? ViPathForm.relative : ViPathForm.name;
    }
  }

  /// Number of components.
  int get componentCount => _componentOffsets.length;

  String componentAt(int index) => PStr.readAt(view, _componentOffsets[index]);

  /// The path components.
  List<String> get components => [for (var i = 0; i < componentCount; i++) componentAt(i)];

  /// The last component, or `''`.
  String get fileName => componentCount == 0 ? '' : componentAt(componentCount - 1);

  /// Directories a [ViPathForm.relative] path climbs from the directory of the file holding
  /// it: the leading empty components less the one that climbs from the file to its directory.
  int get upLevels {
    var empties = 0;
    while (empties < componentCount && componentAt(empties).isEmpty) {
      empties++;
    }
    return empties == 0 ? 0 : empties - 1;
  }

  /// The components after the leading empty ones.
  List<String> get segments {
    final c = components;
    var skip = 0;
    while (skip < c.length && c[skip].isEmpty) {
      skip++;
    }
    return c.sublist(skip);
  }

  /// The path as LabVIEW spells it on Windows: `C:\Users\me\x.vi`, `<vilib>\Utility\x.vi`,
  /// `..\Sub\x.vi` from the directory of the file holding it, `http://host/doc`,
  /// `<Not A Path>`, or a bare `user32.dll`.
  String get text {
    final c = components;
    switch (form) {
      case ViPathForm.empty:
        return '';
      case ViPathForm.notAPath:
        return '<Not A Path>';
      case ViPathForm.symbolic:
      case ViPathForm.name:
        return c.join(r'\');
      case ViPathForm.url:
        return '${c[0]}:${c.sublist(1).join('/')}';
      case ViPathForm.absolute:
        return c.first.isEmpty ? c.join(r'\') : '${c.first}:\\${c.sublist(1).join(r'\')}';
      case ViPathForm.relative:
        return [for (var i = 0; i < upLevels; i++) '..', ...segments].join(r'\');
      case ViPathForm.unc:
        return r'\\' + c.join(r'\');
    }
  }

  /// The byte extent of a `PTH0` whose magic sits at [at] in [bytes], or null when the bytes
  /// there do not hold a complete path.
  static int? extentAt(Uint8List bytes, int at) {
    final framed = at + ViPathLayout.length.end;
    if (at < 0 || framed > bytes.length) return null;
    final view = ByteData.sublistView(bytes, at);
    for (var i = 0; i < _magic.length; i++) {
      if (view.getUint8(i) != _magic[i]) return null;
    }
    final end = framed + ViPathLayout.length.read(view);
    if (end > bytes.length) return null;
    return checkBlockNative(_pathTag, Uint8List.sublistView(bytes, at, end)).fault == BlockFault.none ? end - at : null;
  }

  static final List<int> _magic = 'PTH0'.codeUnits;

  static const layout = ViPathLayout.layout;
}

bool isPth0(Uint8List bytes) => ViPath.extentAt(bytes, 0) == bytes.length;

/// What a [ViPath] spells, see [ViPath.form].
enum ViPathForm {
  /// A path with no components.
  empty,

  /// The [ViPathType.notAPath] type, or a relative path whose one component is `<Not A Path>`.
  notAPath,

  /// An absolute path from a symbolic root such as `<vilib>` or `<helpdir>`.
  symbolic,

  /// An absolute path whose second component begins `//`: a URL, the scheme first.
  url,

  /// An absolute file-system path: a drive letter without its colon, or an empty first
  /// component for a path from the root.
  absolute,

  /// A relative file-system path; its leading empty components climb from the file holding it.
  relative,

  /// A relative path with no leading empty component: a bare .NET assembly or DLL name.
  name,

  /// The [ViPathType.unc] type; not in the corpus.
  unc,
}
