import 'dart:ffi';
import 'dart:typed_data';

import '../generated/catalogue.dart';
import '../generated/doc_tables.dart';
import 'cell_doc.dart';
import 'heap_rows.dart';

enum HeapLead {
  typeDescriptor(0x04),
  openFirst(0x10),
  headerLast(0x12),
  ref(0x14),
  record(0xc4),
  counted(0xc5),
  countedWide(0xc6);

  const HeapLead(this.byte);

  final int byte;
}

enum HeapTagBit {
  alternate(1 << 8),
  short(1 << 9);

  const HeapTagBit(this.bit);

  final int bit;
}

enum AttrWidth {
  u8(1),
  u16(2),
  u24(3),
  rgb(4),
  flag(0),
  f64(null),
  blob(null),
  rect(null),
  container(null);

  const AttrWidth(this.scalarBytes);

  final int? scalarBytes;
}

enum _Attribute {
  none,
  typeDescIndex,
  objFlags,
  backgroundColor,
  fgColor,
  contentColor,
  cosmColorB,
  shortText,
  formatStyle,
  termBounds,
  termBmps,
  chromeColor,
  conNum,
  constValue,
  primResId,
  dIdx,
  selectDefaultCase,
  compressedWireTable,
  lastSignalKind,
  stdNumMin,
  stdNumMax,
  plotColor,
}

enum _CaptureKind { fontRuns, arrayIndex, selector }

enum _Transparent {
  word(0x1),
  flag(0x01),
  rgbMask(0xffffff),
  flagShift(24);

  const _Transparent(this.value);

  final int value;
}

enum _Text {
  printableFirst(0x20),
  printableEnd(0x7f),
  tab(0x09),
  newline(0x0a),
  carriageReturn(0x0d),
  space(0x20),
  formatMarker(0x25),
  pathSeparator(0x2f),
  descriptionRunMin(6),
  printableShareNumerator(9),
  printableShareDenominator(10);

  const _Text(this.value);

  final int value;
}

enum _Path {
  countAt(10),
  componentsAt(12);

  const _Path(this.value);

  final int value;
}

const List<int> _pathMagic = [0x50, 0x54, 0x48, 0x30];
const int _idMask = 0xff;
const int _idPageMask = 0x03;
const int _refLeadMask = 0xfc;
const int _rawIdCount = 0x400;
const int _escapedLen = 0xff;
const int _rectLen = 8;
const int _textLenWord = 4;
const int _noDefaultFrame = 255;
const int _maxU16 = 0xffff;
const int _nibble = 4;
const int _lowNibble = 0x0f;
const int _maxCaptures = 3;
const int _captureEntryDepth = 2;
const int _countedHead = 3;
const int _escapedHead = 5;
const int _lengthBytes = 2;
final int _upperA = 'A'.codeUnitAt(0),
    _upperZ = 'Z'.codeUnitAt(0),
    _lowerA = 'a'.codeUnitAt(0),
    _lowerZ = 'z'.codeUnitAt(0);
final Set<int> _integerConversions = 'bdoxX'.codeUnits.toSet();

class _Capture {
  int owner = -1;
  int depth = 0;
  int first = 0;
  int entry = -1;
  bool inPool = false;
}

Int8List _attributeTable(bool diagram) {
  final table = Int8List(_rawIdCount);
  void put(HeapAttribute attribute, _Attribute which) => table[attribute.raw] = which.index;
  put(HeapAttribute.backgroundColor, _Attribute.backgroundColor);
  put(HeapAttribute.contentColor, _Attribute.contentColor);
  put(HeapAttribute.cosmColorB, _Attribute.cosmColorB);
  put(HeapAttribute.fgColor, _Attribute.fgColor);
  put(HeapAttribute.formatStyle, _Attribute.formatStyle);
  put(HeapAttribute.objFlags, _Attribute.objFlags);
  put(HeapAttribute.shortText, _Attribute.shortText);
  put(HeapAttribute.typeDescIndex, _Attribute.typeDescIndex);
  if (diagram) {
    put(HeapAttribute.compressedWireTable, _Attribute.compressedWireTable);
    put(HeapAttribute.constValue, _Attribute.constValue);
    put(HeapAttribute.dIdx, _Attribute.dIdx);
    put(HeapAttribute.lastSignalKind, _Attribute.lastSignalKind);
    put(HeapAttribute.primResID, _Attribute.primResId);
    put(HeapAttribute.selectDefaultCase, _Attribute.selectDefaultCase);
    put(HeapAttribute.structColor, _Attribute.chromeColor);
    put(HeapAttribute.termBMPs, _Attribute.termBmps);
    put(HeapAttribute.termBounds, _Attribute.termBounds);
  } else {
    put(HeapAttribute.borderColor, _Attribute.chromeColor);
    put(HeapAttribute.conNum, _Attribute.conNum);
    put(HeapAttribute.plotColor, _Attribute.plotColor);
    put(HeapAttribute.stdNumMax, _Attribute.stdNumMax);
    put(HeapAttribute.stdNumMin, _Attribute.stdNumMin);
  }
  return table;
}

final Int8List _diagramAttributes = _attributeTable(true);
final Int8List _panelAttributes = _attributeTable(false);

const int _leadIdShift = 8;
const int _leadIdMask = 0xffff;
const List<HeapOpcode> _readOpcodes = [
  HeapOpcode.bounds,
  HeapOpcode.caption,
  HeapOpcode.size,
  HeapOpcode.formatString,
  HeapOpcode.stringTable,
  HeapOpcode.description,
  HeapOpcode.path,
  HeapOpcode.symbolName,
  HeapOpcode.plotName,
];

Uint8List _interestTable(Int8List attributes) {
  final table = Uint8List(_leadIdMask + 1);
  for (var lead = 0; lead <= _idMask; lead++) {
    for (var id = 0; id <= _idMask; id++) {
      final read = lead == HeapLead.record.byte
          ? _readOpcodes.contains(HeapOpcode.fromByte(id))
          : lead & _refLeadMask == HeapLead.ref.byte || attributes[(lead & _idPageMask) << 8 | id] != 0;
      if (read) table[id << 8 | lead] = 1;
    }
  }
  return table;
}

final Uint8List _diagramInterest = _interestTable(_diagramAttributes);
final Uint8List _panelInterest = _interestTable(_panelAttributes);

bool _isRectRaw(int raw) =>
    raw == HeapAttribute.termBounds.raw ||
    raw == HeapAttribute.totalBounds.raw ||
    raw == HeapAttribute.srcRect.raw ||
    raw == HeapAttribute.savedSize.raw;

bool _isFloatRaw(int raw) =>
    (raw >= HeapAttribute.scaleDMin.raw && raw <= HeapAttribute.scaleDMultiplier.raw) ||
    (raw >= HeapAttribute.stdNumMin.raw && raw <= HeapAttribute.stdNumInc.raw);

int? _nibbleValueBytes(int nibble) => switch (nibble) {
  0x0 || 0xe => 0,
  0x2 => 1,
  0x4 => 2,
  0x6 => 3,
  0x8 => 4,
  _ => null,
};

bool _isAttributeLow(int low) => low == 4 || low == 5 || low == 6;

@pragma('vm:prefer-inline')
bool _printable(int byte) => byte >= _Text.printableFirst.value && byte < _Text.printableEnd.value;

bool _isDescriptionByte(int byte) =>
    _printable(byte) || byte == _Text.tab.value || byte == _Text.newline.value || byte == _Text.carriageReturn.value;

bool _isTrimmed(int byte) =>
    byte == _Text.space.value ||
    byte == _Text.tab.value ||
    byte == _Text.newline.value ||
    byte == _Text.carriageReturn.value;

int _be16(Uint8List b, int at) => b[at] << 8 | b[at + 1];

int _be32(Uint8List b, int at) => b[at] << 24 | b[at + 1] << 16 | b[at + 2] << 8 | b[at + 3];

bool _allPrintable(Uint8List b, int from, int to) {
  for (var i = from; i < to; i++) {
    if (!_printable(b[i])) return false;
  }
  return true;
}

int _countPrintable(Uint8List b, int from, int to) {
  var n = 0;
  for (var i = from; i < to; i++) {
    if (_printable(b[i])) n++;
  }
  return n;
}

final class HeapDescent {
  HeapDescent(this.cells, this.pool);

  final CellSlots cells;
  final List<Uint8List> pool;
  final objects = ObjectRows();
  final bounds = BoundsRows();
  final colors = ColorRows();
  final details = DetailRows();
  final refs = RefRows();
  final textRuns = PairRows();
  final items = PairRows();
  final selectorRanges = RangeRows();
  final selectorStrings = PairRows();
  final plotNames = OwnedRows();
  final plotColors = OwnedRows();
  final constants = ConstantRows();
  final frames = FramesRows();
  final signals = SignalRows();
  final primitives = PrimitiveRows();
  final foreignCalls = ForeignCallRows();
  final numericRanges = RangeValueRows();
  final graphs = GraphRows();
  final heaps = HeapRows();
  final strings = Bytes();
  final blobs = Bytes();

  final int _countedKind = CellKind.counted.index,
      _stringKind = CellKind.string.index,
      _rectKind = CellKind.rect.index,
      _realKind = CellKind.real.index;
  final Uint8List _fixed = Uint8List(_rectLen);
  late final ByteData _fixedView = ByteData.sublistView(_fixed);
  Uint8List _payloadSource = Uint8List(0);
  int _payloadFrom = 0, _payloadTo = 0;

  bool _payload(int kind, int a, int b) {
    if (kind == _rectKind || kind == _realKind) {
      _fixedView
        ..setUint32(0, a)
        ..setUint32(_rectLen ~/ 2, b);
      _payloadSource = _fixed;
      _payloadFrom = 0;
      _payloadTo = _rectLen;
      return true;
    }
    if (kind != _countedKind && kind != _stringKind) return false;
    _payloadSource = byteSlotOf(pool, a);
    _payloadFrom = byteOffsetOf(a);
    _payloadTo = _payloadFrom + b;
    return true;
  }

  bool _bd = false;
  Int8List _attributes = _diagramAttributes;
  Uint8List _interest = _diagramInterest;
  final int _chunkKind = CellKind.chunk.index, _nestKind = CellKind.nest.index;
  final List<_Capture> _captures = List.generate(_CaptureKind.values.length, (_) => _Capture());
  final Int8List _active = Int8List(_maxCaptures);
  int _activeLen = 0;
  final Uint8List _scalar = Uint8List(8);
  bool _scalarPending = false;

  int _attrRaw = 0;
  AttrWidth _attrWidth = AttrWidth.flag;
  int? _attrInt;
  double _attrFloat = 0;
  int _rectTop = 0, _rectLeft = 0, _rectBottom = 0, _rectRight = 0;
  Uint8List? _textSource;
  int _textFrom = 0, _textTo = 0;
  Uint8List? _flatSource;
  int _flatFrom = 0, _flatTo = 0;

  void heap(int root, HeapKind kind, int sectionRow) {
    _bd = kind == HeapKind.blockDiagram;
    _attributes = _bd ? _diagramAttributes : _panelAttributes;
    _interest = _bd ? _diagramInterest : _panelInterest;
    final first = objects.length;
    final slot = cells[root >> cellShift], w = (root & cellMask) * cellWords;
    if (cellKindOf(slot[w]) == CellKind.heap.index) _run(slot[w + 1], slot[w + 2], -1, false);
    for (var i = 0; i < _activeLen; i++) {
      _abandon(_active[i]);
      _captures[_active[i]].owner = -1;
    }
    _activeLen = 0;
    final row = heaps.add();
    heaps.section[row] = sectionRow;
    heaps.kind[row] = kind.index;
    heaps.objectsFirst[row] = first;
    heaps.objectsCount[row] = objects.length - first;
  }

  void _run(int at, int count, int cur, bool skipFirst) {
    final slot = cells[at >> cellShift], interest = _interest, chunk = _chunkKind, nest = _nestKind;
    var w = (at & cellMask) * cellWords;
    final end = w + count * cellWords;
    if (skipFirst) {
      if (cellKindOf(slot[w]) == chunk) _run(slot[w + 1], slot[w + 2], cur, true);
      w += cellWords;
    }
    for (; w < end; w += cellWords) {
      final w0 = slot[w], kind = cellKindOf(w0);
      if (kind == chunk) {
        _run(slot[w + 1], slot[w + 2], cur, false);
      } else if (kind == nest) {
        _nest(slot[w + 1], slot[w + 2], cellLeadOf(w0) != 0, cur);
      } else if (cur >= 0 && (_activeLen != 0 || interest[(w0 >> _leadIdShift) & _leadIdMask] != 0)) {
        _record(kind, w0, slot[w + 1], slot[w + 2], cur);
      }
    }
  }

  void _nest(int at, int count, bool closed, int cur) {
    var open = at;
    var slot = cells[open >> cellShift], w = (open & cellMask) * cellWords;
    while (cellKindOf(slot[w]) == CellKind.chunk.index) {
      open = slot[w + 1];
      slot = cells[open >> cellShift];
      w = (open & cellMask) * cellWords;
    }
    final w0 = slot[w], lead = cellLeadOf(w0);
    if (cellKindOf(w0) == CellKind.open.index && lead <= HeapLead.headerLast.byte) {
      final row = _object(slot[w + 1], slot[w + 2], cur);
      _run(at, count, row, true);
      return;
    }
    final groupTag = cellTagOf(w0) & _idMask;
    for (var i = 0; i < _activeLen; i++) {
      final c = _captures[_active[i]];
      c.depth++;
      _openCapture(_active[i], groupTag);
    }
    if (cur >= 0) _startCapture(groupTag, cur);
    _run(at, count, cur, true);
    if (!closed) return;
    var i = 0;
    while (i < _activeLen) {
      final kind = _active[i], c = _captures[kind];
      c.depth--;
      _closeCapture(kind);
      if (c.depth == 0) {
        c.owner = -1;
        _active.setRange(i, _activeLen - 1, _active, i + 1);
        _activeLen--;
      } else {
        i++;
      }
    }
  }

  int _object(int classCode, int oid, int cur) {
    final o = objects, row = o.add();
    o.oid[row] = oid;
    o.classCode[row] = classCode;
    o.parent[row] = cur;
    o.payload[row] = _payloadOf(classCode);
    o.bounds[row] = -1;
    o.color[row] = -1;
    o.detail[row] = -1;
    if (cur >= 0) {
      o.originTop[row] = o.originTop[cur];
      o.originLeft[row] = o.originLeft[cur];
    }
    return row;
  }

  int _payloadOf(int classCode) {
    if (_bd) {
      if (classCode == BdObjectClass.constant.code) return constants.add();
      if (_hasFrames(classCode)) return frames.add();
      if (classCode == BdObjectClass.signal.code) return signals.add();
      if (classCode == BdObjectClass.primitive.code) return primitives.add();
      if (classCode == BdObjectClass.callLibrary.code) return foreignCalls.add();
      return -1;
    }
    if (_hasNumericRange(classCode)) return numericRanges.add();
    if (classCode == FpObjectClass.graph.code) return graphs.add();
    return -1;
  }

  bool _hasFrames(int classCode) =>
      classCode == BdObjectClass.caseStructure.code ||
      classCode == BdObjectClass.disableStructure.code ||
      classCode == BdObjectClass.eventStructure.code ||
      classCode == BdObjectClass.stackedSequence.code;

  bool _hasNumericRange(int classCode) =>
      classCode == FpObjectClass.numeric.code || classCode == FpObjectClass.enumRing.code;

  void _startCapture(int groupTag, int cur) {
    final classCode = objects.classCode[cur];
    _CaptureKind chosen;
    var inPool = false;
    if (groupTag == HeapGroupTag.fontRunList.byte) {
      chosen = _CaptureKind.fontRuns;
    } else if (_bd &&
        classCode == BdObjectClass.caseStructure.code &&
        (groupTag == HeapGroupTag.selectorRangeList.byte ||
            groupTag == HeapGroupTag.selectorRangeListAlt.byte ||
            groupTag == HeapGroupTag.selectorStringPool.byte)) {
      chosen = _CaptureKind.selector;
      inPool = groupTag == HeapGroupTag.selectorStringPool.byte;
    } else if (_bd && groupTag == HeapGroupTag.arrayIndex.byte && classCode == BdObjectClass.array.code) {
      chosen = _CaptureKind.arrayIndex;
    } else {
      return;
    }
    final c = _captures[chosen.index];
    if (c.owner >= 0) return;
    c
      ..owner = cur
      ..depth = 1
      ..entry = -1
      ..inPool = inPool
      ..first = switch (chosen) {
        _CaptureKind.fontRuns => textRuns.length,
        _CaptureKind.arrayIndex => selectorRanges.length,
        _CaptureKind.selector => inPool ? selectorStrings.length : selectorRanges.length,
      };
    _active[_activeLen++] = chosen.index;
  }

  void _openCapture(int kind, int tag) {
    final c = _captures[kind];
    if (c.depth != _captureEntryDepth ||
        kind == _CaptureKind.arrayIndex.index ||
        c.inPool ||
        tag != HeapGroupTag.entry.byte) {
      return;
    }
    c.entry = kind == _CaptureKind.fontRuns.index ? textRuns.add() : selectorRanges.add();
  }

  void _abandon(int kind) {
    final c = _captures[kind];
    if (kind == _CaptureKind.fontRuns.index) {
      textRuns.truncate(c.first);
    } else if (kind == _CaptureKind.selector.index) {
      if (c.inPool) {
        selectorStrings.truncate(c.first);
      } else {
        selectorRanges.truncate(c.first);
      }
    }
  }

  void _closeCapture(int kind) {
    final c = _captures[kind];
    if (c.depth == 1) c.entry = -1;
    if (c.depth != 0) return;
    final owner = c.owner;
    if (kind == _CaptureKind.fontRuns.index) {
      final len = textRuns.length;
      final detail = objects.detail[owner];
      if (len == c.first || (detail >= 0 && details.textRunsCount[detail] != 0)) return _abandon(kind);
      final at = _detailRow(owner);
      details.textRunsFirst[at] = c.first;
      details.textRunsCount[at] = len - c.first;
    } else if (kind == _CaptureKind.selector.index) {
      final payload = objects.payload[owner];
      if (c.inPool) {
        if (frames.stringsCount[payload] != 0) return _abandon(kind);
        frames.stringsFirst[payload] = c.first;
        frames.stringsCount[payload] = selectorStrings.length - c.first;
      } else {
        if (frames.rangesCount[payload] != 0) return _abandon(kind);
        frames.rangesFirst[payload] = c.first;
        frames.rangesCount[payload] = selectorRanges.length - c.first;
      }
    }
  }

  int _detailRow(int row) {
    final at = objects.detail[row];
    if (at >= 0) return at;
    return objects.detail[row] = details.add();
  }

  int _colorRow(int row) {
    final at = objects.color[row];
    if (at >= 0) return at;
    return objects.color[row] = colors.add();
  }

  bool _hasDetail(int row, ObjectDetailField field) {
    final at = objects.detail[row];
    return at >= 0 && details.present[at] & field.bit != 0;
  }

  int _putBytes(Uint8List source, int from, int to) => strings.addRange(source, from, to);

  void _record(int kind, int w0, int a, int b, int cur) {
    final lead = cellLeadOf(w0), tag = cellTagOf(w0);
    if (_activeLen != 0) {
      for (var i = 0; i < _activeLen; i++) {
        final k = _active[i];
        if (_captures[k].owner == cur && _captured(k, kind, lead, tag, a, b)) return;
      }
    }
    if (lead == HeapLead.record.byte) {
      if (_payload(kind, a, b)) _opcode(tag, cur);
      return;
    }
    if (lead & _refLeadMask == HeapLead.ref.byte) {
      if (kind != CellKind.ref.index) return;
      final at = refs.add();
      refs.owner[at] = cur;
      refs.kind[at] = (lead & _idPageMask) << 8 | (tag & _idMask);
      refs.target[at] = a;
      objects.refsEnd[cur]++;
      return;
    }
    final which = _attributes[(lead & _idPageMask) << 8 | (tag & _idMask)];
    if (which == _Attribute.none.index) return;
    if (!_decodeAttr(kind, lead, tag, a, b)) return;
    _attribute(cur, _Attribute.values[which]);
  }

  bool _decodeAttr(int kind, int lead, int tag, int a, int b) {
    final raw = (lead & _idPageMask) << 8 | (tag & _idMask);
    _attrRaw = raw;
    _attrInt = null;
    _textSource = null;
    _flatSource = null;
    _scalarPending = false;
    if ((lead == HeapLead.counted.byte || lead == HeapLead.countedWide.byte) && _payload(kind, a, b)) {
      final source = _payloadSource, from = _payloadFrom, to = _payloadTo, len = to - from;
      final wide = lead == HeapLead.countedWide.byte;
      final escaped = wide && (tag & HeapTagBit.alternate.bit != 0 || len >= _escapedLen);
      if (wide && !escaped && raw == HeapAttribute.propItemName.raw) {
        _attrWidth = AttrWidth.blob;
        _text(source, from, to);
        _flat(source, from, to);
        return true;
      }
      if (!escaped && len == _rectLen) {
        if (_isRectRaw(raw)) {
          _attrWidth = AttrWidth.rect;
          _rectTop = _be16(source, from).toSigned(16);
          _rectLeft = _be16(source, from + 2).toSigned(16);
          _rectBottom = _be16(source, from + 4).toSigned(16);
          _rectRight = _be16(source, from + 6).toSigned(16);
          return true;
        }
        if (_isFloatRaw(raw)) {
          _attrWidth = AttrWidth.f64;
          _attrFloat = ByteData.sublistView(source, from, to).getFloat64(0);
          _flat(source, from, to);
          return true;
        }
      }
      if (wide && escaped && len >= _textLenWord) {
        final textLen = _be32(source, from);
        final textFrom = from + _textLenWord;
        final textTo = textFrom + textLen <= to ? textFrom + textLen : to;
        final printable = _countPrintable(source, textFrom, textTo);
        if (textTo != textFrom &&
            printable * _Text.printableShareDenominator.value >=
                (textTo - textFrom) * _Text.printableShareNumerator.value) {
          _attrWidth = AttrWidth.blob;
          _text(source, textFrom, textTo);
          _flat(source, from, to);
          return true;
        }
      }
      if (wide && !escaped && raw == HeapAttribute.constValue.raw && len != _rectLen && len >= _textLenWord + 1) {
        final textLen = _be32(source, from);
        if (textLen >= 1 && textLen + _textLenWord <= len) {
          final slack = len - (textLen + _textLenWord);
          final textFrom = from + _textLenWord, textTo = textFrom + textLen;
          if (!(textLen <= 2 && slack >= _rectLen) && _allPrintable(source, textFrom, textTo)) {
            _attrWidth = AttrWidth.blob;
            _text(source, textFrom, textTo);
            _flat(source, from, to);
            return true;
          }
        }
      }
      _attrWidth = AttrWidth.container;
      _attrInt = len > 0 ? source[from] : 0;
      _flat(source, from, to);
      return true;
    }
    if (kind != CellKind.scalar.index) return false;
    final low = lead & _lowNibble, high = lead >> _nibble;
    if (!_isAttributeLow(low)) return false;
    final valueBytes = _nibbleValueBytes(high);
    if (valueBytes == null) return false;
    _attrInt = switch (high) {
      0x0 => 0,
      0xe => 1,
      _ => a,
    };
    _attrWidth = switch (high) {
      0x2 => AttrWidth.u8,
      0x4 => AttrWidth.u16,
      0x6 => AttrWidth.u24,
      0x8 => AttrWidth.rgb,
      _ => AttrWidth.flag,
    };
    if (valueBytes != 0) {
      _scalarPending = true;
      _flat(_scalar, 0, valueBytes);
    }
    return true;
  }

  void _scalarBytes() {
    if (!_scalarPending) return;
    _scalarPending = false;
    final value = _attrInt!, n = _flatTo;
    for (var i = 0; i < n; i++) {
      _scalar[i] = (value >> (8 * (n - 1 - i))) & _idMask;
    }
  }

  void _text(Uint8List source, int from, int to) {
    _textSource = source;
    _textFrom = from;
    _textTo = to;
  }

  void _flat(Uint8List source, int from, int to) {
    _flatSource = source;
    _flatFrom = from;
    _flatTo = to;
  }

  int? _rgb() {
    final value = _attrInt;
    if (value == null || _attrWidth.scalarBytes == null) return null;
    final color = value & _Transparent.rgbMask.value;
    if (value == _Transparent.word.value ||
        (color == 0 && value >> _Transparent.flagShift.value == _Transparent.flag.value)) {
      return null;
    }
    return color;
  }

  int _signed(int value) => switch (_attrWidth) {
    AttrWidth.u8 => value.toSigned(8),
    AttrWidth.u16 => value.toSigned(16),
    AttrWidth.u24 => value.toSigned(24),
    _ => value.toSigned(32),
  };

  bool _captured(int kind, int cellKind, int lead, int tag, int a, int b) {
    final c = _captures[kind];
    final inPool = kind == _CaptureKind.selector.index && c.inPool;
    final poolRecord = inPool && lead == HeapLead.record.byte;
    final decoded = !poolRecord && _decodeAttr(cellKind, lead, tag, a, b);
    final value = decoded ? _attrInt : null;
    if (inPool) {
      if (poolRecord) {
        if (!_payload(cellKind, a, b)) return false;
        final source = _payloadSource, from = _payloadFrom, len = _payloadTo - _payloadFrom;
        final escaped = tag & HeapTagBit.alternate.bit != 0 || len >= _escapedLen;
        if (!escaped) {
          _selectorString(_putBytes(source, from, from + len), len);
          return true;
        }
        if (_countedHead + _escapedLen > _escapedHead + len) return false;
        final at = strings.length;
        strings
          ..addByte(len >> 8)
          ..addByte(len & _idMask);
        _putBytes(source, from, from + _escapedLen - _lengthBytes);
        _selectorString(at, _escapedLen);
        return true;
      }
      if (value == null) return false;
      _scalarBytes();
      final width = _attrWidth.scalarBytes ?? 0;
      var from = 0;
      while (from < width && _scalar[from] == 0) {
        from++;
      }
      _selectorString(_putBytes(_scalar, from, width), width - from);
      return true;
    }
    if (value == null) return false;
    if (kind != _CaptureKind.arrayIndex.index && c.entry < 0) return false;
    final raw = _attrRaw;
    if (kind == _CaptureKind.arrayIndex.index) {
      if (raw != HeapAttribute.arrayElemValue.raw) return false;
      final at = _detailRow(c.owner);
      details.arrayIndex[at] = value;
      details.present[at] |= ObjectDetailField.arrayIndex.bit;
      return true;
    }
    if (kind == _CaptureKind.fontRuns.index) {
      if (raw == HeapFontRunField.start.raw) {
        textRuns.first[c.entry] = value;
      } else if (raw == HeapFontRunField.fontId.raw) {
        textRuns.second[c.entry] = value;
      } else {
        return false;
      }
      return true;
    }
    final entry = c.entry;
    if (raw == HeapSelectorRangeField.low.raw) {
      selectorRanges.low[entry] = _signed(value);
    } else if (raw == HeapSelectorRangeField.high.raw) {
      selectorRanges.high[entry] = _signed(value);
    } else if (raw == HeapSelectorRangeField.lowBound.raw) {
      selectorRanges.lowBound[entry] = value;
    } else if (raw == HeapSelectorRangeField.highBound.raw) {
      selectorRanges.highBound[entry] = value;
    } else if (raw == HeapSelectorRangeField.frame.raw) {
      selectorRanges.frame[entry] = value;
    } else {
      return false;
    }
    return true;
  }

  void _selectorString(int at, int len) {
    final row = selectorStrings.add();
    selectorStrings.first[row] = at;
    selectorStrings.second[row] = len;
  }

  void _opcode(int tag, int cur) {
    final source = _payloadSource, from = _payloadFrom, to = _payloadTo, b = to - from;
    final o = objects;
    switch (HeapOpcode.fromByte(tag & _idMask)) {
      case HeapOpcode.bounds:
        if (o.bounds[cur] >= 0 || b != _rectLen) return;
        final top = _be16(source, from).toSigned(16), left = _be16(source, from + 2).toSigned(16);
        final bottom = _be16(source, from + 4).toSigned(16), right = _be16(source, from + 6).toSigned(16);
        final at = bounds.add();
        o.bounds[cur] = at;
        bounds.top[at] = top;
        bounds.left[at] = left;
        bounds.bottom[at] = bottom;
        bounds.right[at] = right;
        final originTop = (o.originTop[cur] + top).toSigned(32), originLeft = (o.originLeft[cur] + left).toSigned(32);
        o.originTop[cur] = originTop;
        o.originLeft[cur] = originLeft;
        bounds.absTop[at] = originTop;
        bounds.absLeft[at] = originLeft;
        bounds.absBottom[at] = originTop + bottom - top;
        bounds.absRight[at] = originLeft + right - left;
      case HeapOpcode.caption:
        if (_hasDetail(cur, ObjectDetailField.label)) return;
        final text = _putText(source, from, to);
        if (text < 0) return;
        final at = _detailRow(cur);
        details.labelAt[at] = text;
        details.labelLen[at] = strings.length - text;
        details.labelLength[at] = _recordLength(tag, b);
        details.present[at] |= ObjectDetailField.label.bit | ObjectDetailField.labelRecord.bit;
      case HeapOpcode.size:
        o.termCount[cur]++;
      case HeapOpcode.formatString:
        if (o.typeEvidence[cur] & TypeEvidence.numeric.bit != 0) return;
        o.typeEvidence[cur] |= TypeEvidence.numeric.bit | _formatEvidence(source, from, to);
      case HeapOpcode.stringTable:
        o.typeEvidence[cur] |= TypeEvidence.enumRing.bit;
        final detail = o.detail[cur];
        if (detail < 0 || details.itemsCount[detail] == 0) _items(cur, source, from, to);
      case HeapOpcode.description:
        if (_hasDetail(cur, ObjectDetailField.helpText)) return;
        final text = _putDescription(source, from, to);
        if (text < 0) return;
        final at = _detailRow(cur);
        details.helpTextAt[at] = text;
        details.helpTextLen[at] = strings.length - text;
        details.present[at] |= ObjectDetailField.helpText.bit;
      case HeapOpcode.path:
        o.typeEvidence[cur] |= TypeEvidence.path.bit;
        if (!_bd || o.classCode[cur] != BdObjectClass.callLibrary.code) return;
        final at = o.payload[cur];
        if (foreignCalls.present[at] & BdForeignCallField.libraryPath.bit != 0) return;
        final text = _putPath(source, from, to);
        if (text < 0) return;
        foreignCalls.pathAt[at] = text;
        foreignCalls.pathLen[at] = strings.length - text;
        foreignCalls.present[at] |= BdForeignCallField.libraryPath.bit;
      case HeapOpcode.symbolName:
        o.typeEvidence[cur] |= TypeEvidence.clnNode.bit;
        if (!_bd || o.classCode[cur] != BdObjectClass.callLibrary.code) return;
        final at = o.payload[cur];
        if (foreignCalls.present[at] & BdForeignCallField.entryPoint.bit != 0) return;
        final text = _putText(source, from, to);
        if (text < 0) return;
        foreignCalls.entryAt[at] = text;
        foreignCalls.entryLen[at] = strings.length - text;
        foreignCalls.present[at] |= BdForeignCallField.entryPoint.bit;
      case HeapOpcode.plotName:
        if (_bd || o.classCode[cur] != FpObjectClass.graph.code) return;
        final text = _putText(source, from, to);
        if (text < 0) return;
        final graph = o.payload[cur], at = plotNames.add();
        plotNames.owner[at] = graph;
        plotNames.first[at] = text;
        plotNames.second[at] = strings.length - text;
        graphs.namesCount[graph]++;
      default:
    }
  }

  int _recordLength(int tag, int len) {
    final escaped = tag & HeapTagBit.alternate.bit != 0 || len >= _escapedLen;
    return (escaped ? _escapedHead : _countedHead) + len;
  }

  int _formatEvidence(Uint8List b, int from, int to) {
    var at = from;
    while (at < to && b[at] != _Text.formatMarker.value) {
      at++;
    }
    for (at++; at < to; at++) {
      final byte = b[at];
      if ((byte >= _upperA && byte <= _upperZ) || (byte >= _lowerA && byte <= _lowerZ)) {
        return _integerConversions.contains(byte) ? TypeEvidence.integerFormat.bit : 0;
      }
    }
    return 0;
  }

  int _putText(Uint8List b, int from, int to) {
    if (from == to) return -1;
    var returns = false;
    for (var i = from; i < to; i++) {
      final byte = b[i];
      if (byte == _Text.carriageReturn.value) {
        returns = true;
      } else if ((byte < _Text.printableFirst.value && byte != _Text.tab.value && byte != _Text.newline.value) ||
          byte >= _Text.printableEnd.value) {
        return -1;
      }
    }
    if (!returns) return _putBytes(b, from, to);
    final at = strings.length;
    strings.reserve(to - from);
    for (var i = from; i < to; i++) {
      if (b[i] == _Text.carriageReturn.value && i + 1 < to && b[i + 1] == _Text.newline.value) i++;
      strings.addByte(b[i] == _Text.carriageReturn.value ? _Text.newline.value : b[i]);
    }
    return at;
  }

  int _putPrintable(Uint8List b, int from, int to) {
    final at = strings.length;
    strings.reserve(to - from);
    for (var i = from; i < to; i++) {
      if (_printable(b[i])) strings.addByte(b[i]);
    }
    return at;
  }

  int _putDescription(Uint8List b, int from, int to) {
    final at = strings.length, len = to - from;
    if (len != 0) {
      var printable = 0;
      for (var i = from; i < to; i++) {
        if (_isDescriptionByte(b[i])) printable++;
      }
      if (printable * _Text.printableShareDenominator.value >= len * _Text.printableShareNumerator.value) {
        strings.reserve(len);
        var leading = true;
        for (var i = from; i < to; i++) {
          final byte = b[i];
          if (!_isDescriptionByte(byte) || (leading && _isTrimmed(byte))) continue;
          leading = false;
          strings.addByte(byte);
        }
        while (strings.length > at && _isTrimmed(strings.data[strings.length - 1])) {
          strings.length--;
        }
        return at;
      }
    }
    var runs = 0;
    var i = from;
    while (i < to) {
      final run = b[i];
      if (run >= _Text.descriptionRunMin.value && i + 1 + run <= to && _allDescription(b, i + 1, i + 1 + run)) {
        if (runs != 0) strings.addByte(_Text.newline.value);
        _putBytes(b, i + 1, i + 1 + run);
        runs++;
        i += 1 + run;
      } else {
        i++;
      }
    }
    return runs == 0 ? -1 : at;
  }

  bool _allDescription(Uint8List b, int from, int to) {
    for (var i = from; i < to; i++) {
      if (!_isDescriptionByte(b[i])) return false;
    }
    return true;
  }

  int _putPath(Uint8List b, int from, int to) {
    final len = to - from;
    if (len < _Path.componentsAt.value) return -1;
    for (var i = 0; i < _pathMagic.length; i++) {
      if (b[from + i] != _pathMagic[i]) return -1;
    }
    final at = strings.length, count = _be16(b, from + _Path.countAt.value);
    var parts = 0;
    var i = from + _Path.componentsAt.value;
    for (var component = 0; component < count && i < to; component++) {
      final part = b[i];
      if (i + 1 + part > to || !_allPrintable(b, i + 1, i + 1 + part)) break;
      if (parts != 0) strings.addByte(_Text.pathSeparator.value);
      _putBytes(b, i + 1, i + 1 + part);
      parts++;
      i += 1 + part;
    }
    return parts == 0 ? -1 : at;
  }

  void _items(int cur, Uint8List b, int from, int to) {
    final firstItem = items.length, firstByte = strings.length;
    var i = from;
    while (i < to) {
      final len = b[i++];
      if (len == 0) continue;
      if (i + len > to || !_allPrintable(b, i, i + len)) {
        items.truncate(firstItem);
        strings.length = firstByte;
        return;
      }
      final row = items.add();
      items.first[row] = _putBytes(b, i, i + len);
      items.second[row] = len;
      i += len;
    }
    if (items.length == firstItem) return;
    final at = _detailRow(cur);
    details.itemsFirst[at] = firstItem;
    details.itemsCount[at] = items.length - firstItem;
  }

  int _blob() {
    _scalarBytes();
    return blobs.addRange(_flatSource!, _flatFrom, _flatTo);
  }

  void _attribute(int row, _Attribute which) {
    final o = objects, classCode = o.classCode[row], payload = o.payload[row];
    switch (which) {
      case _Attribute.none:
        return;
      case _Attribute.typeDescIndex:
        final value = _attrInt;
        if (value == null || o.present[row] & ObjectField.typeDescIdx.bit != 0) return;
        o.present[row] |= ObjectField.typeDescIdx.bit;
        o.typeDescIdx[row] = value;
      case _Attribute.objFlags:
        final value = _attrInt;
        if (value == null || o.present[row] & ObjectField.objFlags.bit != 0) return;
        o.present[row] |= ObjectField.objFlags.bit;
        o.objFlags[row] = value;
      case _Attribute.backgroundColor || _Attribute.fgColor || _Attribute.contentColor || _Attribute.chromeColor:
        final value = _rgb();
        if (value == null) return;
        final field = switch (which) {
          _Attribute.backgroundColor => ObjectColorField.bgRgb,
          _Attribute.fgColor => ObjectColorField.fgRgb,
          _Attribute.contentColor => ObjectColorField.contentRgb,
          _ => ObjectColorField.chromeRgb,
        };
        final known = o.color[row];
        if (known >= 0 && colors.present[known] & field.bit != 0) return;
        final at = _colorRow(row);
        colors.present[at] |= field.bit;
        (switch (field) {
          ObjectColorField.bgRgb => colors.bg,
          ObjectColorField.fgRgb => colors.fg,
          ObjectColorField.contentRgb => colors.content,
          ObjectColorField.chromeRgb => colors.chrome,
        })[at] = value;
      case _Attribute.cosmColorB:
        final value = _attrInt;
        if (value == null) return;
        if (classCode != (_bd ? BdObjectClass.textLabel.code : FpObjectClass.textLabel.code)) return;
        if (_hasDetail(row, ObjectDetailField.labelModeWord)) return;
        final at = _detailRow(row);
        details.present[at] |= ObjectDetailField.labelModeWord.bit;
        details.labelModeWord[at] = value;
      case _Attribute.shortText:
        final flat = _flatSource;
        if (flat == null || _attrInt == null || _attrWidth.scalarBytes == null) return;
        _scalarBytes();
        if (!_allPrintable(flat, _flatFrom, _flatTo) || _hasDetail(row, ObjectDetailField.label)) return;
        final at = _detailRow(row);
        final put = _putBytes(flat, _flatFrom, _flatTo);
        details.present[at] |= ObjectDetailField.label.bit;
        details.labelAt[at] = put;
        details.labelLen[at] = _flatTo - _flatFrom;
      case _Attribute.formatStyle:
        final flat = _flatSource;
        if (flat == null) return;
        _scalarBytes();
        if (_flatTo == _flatFrom ||
            flat[_flatFrom] != _Text.formatMarker.value ||
            !_allPrintable(flat, _flatFrom, _flatTo)) {
          return;
        }
        if (_hasDetail(row, ObjectDetailField.displayFormat)) return;
        final at = _detailRow(row);
        final put = _putBytes(flat, _flatFrom, _flatTo);
        details.present[at] |= ObjectDetailField.displayFormat.bit;
        details.displayFormatAt[at] = put;
        details.displayFormatLen[at] = _flatTo - _flatFrom;
      case _Attribute.termBounds:
        if (_attrWidth != AttrWidth.rect || o.present[row] & ObjectField.termBounds.bit != 0) return;
        o.present[row] |= ObjectField.termBounds.bit;
        o.termBoundsTop[row] = _rectTop;
        o.termBoundsLeft[row] = _rectLeft;
        o.termBoundsBottom[row] = _rectBottom;
        o.termBoundsRight[row] = _rectRight;
      case _Attribute.termBmps:
        final value = _attrInt;
        if (value == null || _hasDetail(row, ObjectDetailField.termBmp)) return;
        final at = _detailRow(row);
        details.present[at] |= ObjectDetailField.termBmp.bit;
        details.termBmp[at] = value;
      case _Attribute.conNum:
        final value = _attrInt;
        if (value == null) return;
        if (classCode != FpObjectClass.dco.code || _hasDetail(row, ObjectDetailField.conNum)) return;
        final at = _detailRow(row);
        details.present[at] |= ObjectDetailField.conNum.bit;
        details.conNum[at] = value;
      case _Attribute.constValue:
        if (classCode != BdObjectClass.constant.code) return;
        final at = payload;
        final text = _textSource;
        if (text != null &&
            _countPrintable(text, _textFrom, _textTo) != 0 &&
            constants.present[at] & BdConstantField.text.bit == 0) {
          constants.present[at] |= BdConstantField.text.bit;
          final put = _putPrintable(text, _textFrom, _textTo);
          constants.textAt[at] = put;
          constants.textLen[at] = strings.length - put;
        }
        if (constants.present[at] & BdConstantField.raw.bit != 0) return;
        constants.scalar[at] = _attrWidth.scalarBytes != null ? 1 : 0;
        if (_flatSource == null) return;
        constants.rawAt[at] = _blob();
        constants.rawLen[at] = _flatTo - _flatFrom;
        constants.present[at] |= BdConstantField.raw.bit;
      case _Attribute.primResId:
        final value = _attrInt;
        if (value == null || classCode != BdObjectClass.primitive.code || _attrWidth != AttrWidth.u16) return;
        if (primitives.present[payload] & BdPrimitiveField.primResId.bit != 0) return;
        primitives.present[payload] |= BdPrimitiveField.primResId.bit;
        primitives.primResId[payload] = value;
      case _Attribute.dIdx:
        final value = _attrInt;
        if (value == null || !_hasFrames(classCode)) return;
        if (frames.present[payload] & BdFramesField.dIdx.bit != 0) return;
        frames.present[payload] |= BdFramesField.dIdx.bit;
        frames.dIdx[payload] = value;
      case _Attribute.selectDefaultCase:
        final value = _attrInt;
        if (value == null || classCode != BdObjectClass.caseStructure.code || value == _noDefaultFrame) return;
        if (frames.present[payload] & BdFramesField.defaultFrame.bit != 0) return;
        frames.present[payload] |= BdFramesField.defaultFrame.bit;
        frames.defaultFrame[payload] = value;
      case _Attribute.compressedWireTable:
        if (_flatSource == null || classCode != BdObjectClass.signal.code) return;
        if (signals.present[payload] & BdSignalField.wireTable.bit != 0) return;
        signals.present[payload] |= BdSignalField.wireTable.bit;
        signals.wireTableAt[payload] = _blob();
        signals.wireTableLen[payload] = _flatTo - _flatFrom;
      case _Attribute.lastSignalKind:
        final value = _attrInt;
        if (value == null || classCode != BdObjectClass.signal.code || value > _maxU16) return;
        if (signals.present[payload] & BdSignalField.lastSignalKind.bit != 0) return;
        signals.present[payload] |= BdSignalField.lastSignalKind.bit;
        signals.lastSignalKind[payload] = value;
      case _Attribute.stdNumMin || _Attribute.stdNumMax:
        if (!_hasNumericRange(classCode) || _attrWidth != AttrWidth.f64) return;
        final field = which == _Attribute.stdNumMin ? FpNumericRangeField.min : FpNumericRangeField.max;
        if (numericRanges.present[payload] & field.bit != 0) return;
        numericRanges.present[payload] |= field.bit;
        (field == FpNumericRangeField.min ? numericRanges.min : numericRanges.max)[payload] = _attrFloat;
      case _Attribute.plotColor:
        final value = _rgb();
        if (value == null || classCode != FpObjectClass.graph.code) return;
        final at = plotColors.add();
        plotColors.owner[at] = payload;
        plotColors.first[at] = value;
        graphs.colorsCount[payload]++;
    }
  }

  DocTables tables(DocTables native) {
    final refTable = refs.grouped(Uint32List.sublistView(objects.refsEnd, 0, objects.length));
    final graphCount = graphs.length;
    final namesFirst = Uint32List(graphCount), colorsFirst = Uint32List(graphCount);
    final namesCount = Uint32List.sublistView(graphs.namesCount, 0, graphCount);
    final colorsCount = Uint32List.sublistView(graphs.colorsCount, 0, graphCount);
    final names = plotNames.grouped(namesFirst, namesCount);
    final plotColorRows = plotColors.grouped(colorsFirst, colorsCount);
    return DocTables(
      file: native.file,
      inflated: native.inflated,
      strings: strings.view(),
      spanStrings: native.spanStrings,
      container: native.container.fork(),
      block: native.block.fork(),
      section: native.section.fork(),
      heap: heaps.table(),
      span: native.span.fork(),
      spanText: native.spanText.fork(),
      object: objects.table(),
      objectBounds: bounds.table(),
      objectColor: colors.table(),
      objectDetail: details.table(),
      ref: refTable,
      textRun: textRuns.textRuns(),
      item: items.items(),
      selectorRange: selectorRanges.table(),
      selectorString: selectorStrings.selectorStrings(),
      plotName: PlotNameTable.of(plotNames.length, names.owner, names.first, names.second)..detached = true,
      plotColor: PlotColorTable.of(plotColors.length, plotColorRows.owner, plotColorRows.first)..detached = true,
      bdConstant: constants.table(),
      bdFrames: frames.table(),
      bdSignal: signals.table(),
      bdPrimitive: primitives.table(),
      bdForeignCall: foreignCalls.table(),
      fpNumericRange: numericRanges.table(),
      fpGraph: FpGraphTable.of(graphCount, namesFirst, namesCount, colorsFirst, colorsCount)..detached = true,
      typePool: native.typePool.fork(),
      type: native.type.fork(),
      typeWord: native.typeWord.fork(),
      typeText: native.typeText.fork(),
      typeMap: native.typeMap.fork(),
      typeMapEntry: native.typeMapEntry.fork(),
      typeHeap: native.typeHeap.fork(),
      dataSpace: native.dataSpace.fork(),
      dataSpaceSlot: native.dataSpaceSlot.fork(),
      blockDecode: native.blockDecode.fork(),
      blockItem: native.blockItem.fork(),
      linkInfo: native.linkInfo.fork(),
      linkEntry: native.linkEntry.fork(),
      instance: native.instance.fork(),
      compiledCode: native.compiledCode.fork(),
      codeSymbol: native.codeSymbol.fork(),
    );
  }
}
