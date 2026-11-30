/// The pure-Dart producer of a document's heap tables: [produceHeaps] replays every `BDHb`
/// and `FPHb` body record by record and writes each object header, record, reference and
/// attribute straight into the columns of `object` and its side tables.
///
/// Which records feed which columns:
///
/// ```text
/// record                                   column
/// object header                            oid, classCode, offset, parent, payload
/// C4 bounds (0x2d)                         bounds, boundsOffset; absBounds accumulates the
///                                          ancestors' origins
/// C4 size (0x1f)                           termCount, one per record
/// C4 caption (0x22), attribute shortText   label, labelOffset, labelLength
/// C4 formatString (0x74)                   typeEvidence (format conversion character)
/// C4 stringTable (0x2e)                    items
/// C4 description (0x19)                    helpText
/// C4 path (0xa4), symbolName (0xc4)        bd_foreign_call
/// C4 plotName (0x27)                       plot_name
/// reference records                        ref
/// attributes                               typeDescIdx, objFlags, displayFormat, bgRgb, fgRgb,
///                                          contentRgb, labelModeWord, termBounds, termBmp,
///                                          chromeRgb, conNum, bd_constant, bd_frames,
///                                          bd_signal, bd_primitive, fp_numeric_range,
///                                          plot_color
/// font run groups                          text_run
/// array index group                        arrayIndex
/// case selector groups                     selector_range, selector_string
/// ```
library;

import 'dart:typed_data';

import '../block_diagram/bd_object.dart';
import '../front_panel/fp_object.dart';
import '../generated/doc_tables.dart';
import '../heap/heap.dart';
import '../heap/heap_object.dart';
import 'produce_doc.dart';

/// A group of records the walk routes to one owner object until the group closes.
final class _Capture {
  int owner = -1;

  /// How many groups are open inside the capture, its own included.
  int depth = 0;
  int first = 0;
  int entry = -1;
  bool inPool = false;
}

/// One attribute record as the walk read it: a scalar word taken straight from the bytes, or
/// the decoded record for every other width.
final class _AttrReading {
  int _scalar = 0;
  int _scalarBytes = 0;
  int _offset = 0;
  HeapAttr? _decoded;
  void scalar(int value, int bytes, int offset) {
    _scalar = value;
    _scalarBytes = bytes;
    _offset = offset;
    _decoded = null;
  }

  void decoded(HeapAttr attr, int offset) {
    _decoded = attr;
    _offset = offset;
  }

  int? get asInt => _decoded == null ? _scalar : _decoded!.asInt;
  double? get asDouble => _decoded?.asDouble;
  String? get asString => _decoded?.asString;
  String? get asciiText => _decoded?.asciiText;
  HeapRect? get asRect => _decoded?.asRect;

  /// The bytes of a scalar payload; null for a container or point.
  int? get scalarBytes => _decoded == null ? _scalarBytes : heapAttrScalarBytes(_decoded!.width);
  int flatStart(Uint8List body) {
    final decoded = _decoded;
    if (decoded == null) return _offset + 2;
    if (decoded.rawValueBytes case final raw?) return raw.offsetInBytes - body.offsetInBytes;
    final bytes = heapAttrScalarBytes(decoded.width);
    return bytes == null || bytes == 0 || decoded.asInt == null ? -1 : _offset + 2;
  }

  int get flatLength => _decoded == null ? _scalarBytes : _decoded!.rawValueBytes?.length ?? scalarBytes!;

  /// A colour payload as `0xRRGGBB`; null for the transparent encodings.
  int? get rgb {
    final decoded = _decoded;
    if (decoded == null) return _colorRgb(_scalar);
    return decoded.kind == HeapAttrKind.color && decoded.value is int ? _colorRgb(decoded.value as int) : null;
  }

  static int? _colorRgb(int value) {
    final rgb = value & 0xffffff;
    return value == 0x1 || (rgb == 0 && value >>> 24 == 0x01) ? null : rgb;
  }
}

List<bool> _attributeTable(Set<HeapAttribute> own) {
  final table = List<bool>.filled(kHeapRawIdCount, false);
  for (final attribute in own) {
    table[attribute.raw] = true;
  }
  return table;
}

const Set<HeapAttribute> _sharedAttributes = {
  HeapAttribute.backgroundColor,
  HeapAttribute.contentColor,
  HeapAttribute.cosmColorB,
  HeapAttribute.fgColor,
  HeapAttribute.formatStyle,
  HeapAttribute.objFlags,
  HeapAttribute.shortText,
  HeapAttribute.typeDescIndex,
};

/// The attributes each [HeapKind]'s walk reads; it decodes no other.
final List<List<bool>> _attributesOf = [
  _attributeTable({
    ..._sharedAttributes,
    HeapAttribute.compressedWireTable,
    HeapAttribute.constValue,
    HeapAttribute.dIdx,
    HeapAttribute.lastSignalKind,
    HeapAttribute.primResID,
    HeapAttribute.selectDefaultCase,
    HeapAttribute.structColor,
    HeapAttribute.termBMPs,
    HeapAttribute.termBounds,
  }),
  _attributeTable({
    ..._sharedAttributes,
    HeapAttribute.borderColor,
    HeapAttribute.conNum,
    HeapAttribute.plotColor,
    HeapAttribute.stdNumMax,
    HeapAttribute.stdNumMin,
  }),
];

int _signedAtWidth(int value, HeapAttrWidth width) => switch (width) {
  HeapAttrWidth.u8 => value.toSigned(8),
  HeapAttrWidth.u16 => value.toSigned(16),
  HeapAttrWidth.u24 => value.toSigned(24),
  HeapAttrWidth.rgb => value.toSigned(32),
  _ => value,
};

const int _bytesPerObjectEstimate = 40, _bytesPerRefEstimate = 80;

void produceHeaps(DocTables t) {
  final sections = t.section;
  final own = t.container.length == 0 ? sections.length : t.container.ownSections[0];
  final walk = _HeapWalk(t);
  var heapBytes = 0;
  for (var row = 0; row < own; row++) {
    if (heapTagWords.contains(sections.tag[row])) heapBytes += sections.bodyLen[row];
  }
  t.object.reserve(heapBytes ~/ _bytesPerObjectEstimate);
  t.ref.reserve(heapBytes ~/ _bytesPerRefEstimate);
  for (final kind in HeapKind.values) {
    for (var row = 0; row < own; row++) {
      if (sections.tag[row] != heapTagWords[kind.index] || sections.bodyLen[row] < 6) continue;
      final at = sections.bodyAt[row];
      final arena = sections.compressed[row] != 0 ? t.inflated : t.file;
      walk.heap(Uint8List.sublistView(arena, at, at + sections.bodyLen[row]), kind, row);
    }
  }
  walk.finish();
}

final class _HeapWalk {
  _HeapWalk(this.t);
  final DocTables t;
  final ByteArena _strings = ByteArena();
  final _AttrReading _reading = _AttrReading();
  final _Capture _fontRuns = _Capture(), _arrayIndex = _Capture(), _selector = _Capture();
  final List<_Capture> _active = [];
  Int32List _originTop = Int32List(0), _originLeft = Int32List(0);
  Int32List _scopeRow = Int32List(64), _scopeTag = Int32List(64);
  static const int _objectScope = -1;
  void finish() {
    t.strings = _strings.take();
    final ref = t.ref;
    final refTo = _grouped(ref.owner, ref.length, t.object.refsFirst, t.object.refsCount);
    ref
      ..owner = _scatter(ref.owner, Uint32List(ref.length), refTo)
      ..kind = _scatter(ref.kind, Uint16List(ref.length), refTo)
      ..target = _scatter(ref.target, Uint32List(ref.length), refTo);
    final names = t.plotName, colors = t.plotColor;
    if (names.length != 0) {
      final to = _grouped(names.owner, names.length, t.fpGraph.plotNamesFirst, t.fpGraph.plotNamesCount);
      names
        ..owner = _scatter(names.owner, Uint32List(names.length), to)
        ..textAt = _scatter(names.textAt, Uint32List(names.length), to)
        ..textLen = _scatter(names.textLen, Uint32List(names.length), to);
    }
    if (colors.length != 0) {
      final to = _grouped(colors.owner, colors.length, t.fpGraph.plotColorsFirst, t.fpGraph.plotColorsCount);
      colors
        ..owner = _scatter(colors.owner, Uint32List(colors.length), to)
        ..rgb = _scatter(colors.rgb, Uint32List(colors.length), to);
    }
  }

  static Uint32List _grouped(Uint32List owner, int n, Uint32List first, Uint32List count) {
    var at = 0;
    for (var i = 0; i < first.length; i++) {
      first[i] = at;
      at += count[i];
    }
    final to = Uint32List(n);
    for (var i = 0; i < n; i++) {
      to[i] = first[owner[i]]++;
    }
    for (var i = 0; i < first.length; i++) {
      first[i] -= count[i];
    }
    return to;
  }

  static L _scatter<L extends List<int>>(L from, L out, Uint32List to) {
    for (var i = 0; i < to.length; i++) {
      out[to[i]] = from[i];
    }
    return out;
  }

  void _push(int depth, int row, int tag) {
    if (depth == _scopeRow.length) {
      _scopeRow = Int32List(depth * 2)..setRange(0, depth, _scopeRow);
      _scopeTag = Int32List(depth * 2)..setRange(0, depth, _scopeTag);
    }
    _scopeRow[depth] = row;
    _scopeTag[depth] = tag;
  }

  int _putString(String text) => _strings.add(Uint8List.fromList(text.codeUnits));
  int _putText(Uint8List body, int start, int end) {
    if (start == end) return -1;
    var returns = false;
    for (var i = start; i < end; i++) {
      final byte = body[i];
      if (byte == 0x0d) {
        returns = true;
      } else if ((byte < 0x20 && byte != 0x09 && byte != 0x0a) || byte >= 0x7f) {
        return -1;
      }
    }
    if (!returns) return _strings.add(body, start, end);
    final at = _strings.length;
    for (var i = start; i < end; i++) {
      if (body[i] == 0x0d && i + 1 < end && body[i + 1] == 0x0a) i++;
      _strings.addByte(body[i] == 0x0d ? 0x0a : body[i]);
    }
    return at;
  }

  void _items(int cur, Uint8List body, int start, int end) {
    final items = t.item;
    final firstItem = items.length, firstByte = _strings.length;
    for (var i = start; i < end;) {
      final len = body[i++];
      if (len == 0) continue;
      if (i + len > end || !allPrintable(body, i, i + len)) {
        items.length = firstItem;
        _strings.length = firstByte;
        return;
      }
      final row = items.add();
      items.textAt[row] = _strings.add(body, i, i + len);
      items.textLen[row] = len;
      i += len;
    }
    t.object.itemsFirst[cur] = firstItem;
    t.object.itemsCount[cur] = items.length - firstItem;
  }

  void _openCapture(_Capture capture, int tag) {
    if (capture.depth != 2 || identical(capture, _arrayIndex) || capture.inPool) return;
    if (identical(capture, _fontRuns) && tag == HeapGroupTag.fontRun.tag) {
      capture.entry = t.textRun.add();
      t.textRun.start[capture.entry] = t.textRun.fontId[capture.entry] = 0;
    } else if (identical(capture, _selector) && tag == HeapGroupTag.selectorRange.tag) {
      final ranges = t.selectorRange, row = capture.entry = ranges.add();
      ranges.low[row] = ranges.high[row] = ranges.lowBound[row] = ranges.highBound[row] = ranges.frame[row] = 0;
    }
  }

  void _closeCapture(_Capture capture) {
    if (capture.depth == 1) capture.entry = -1;
    if (capture.depth != 0) return;
    final o = t.object, frames = t.bdFrames, owner = capture.owner, first = capture.first;
    if (identical(capture, _fontRuns)) {
      if (t.textRun.length == first || o.textRunsCount[owner] != 0) return _abandon(capture);
      o.textRunsFirst[owner] = first;
      o.textRunsCount[owner] = t.textRun.length - first;
    } else if (identical(capture, _selector) && capture.inPool) {
      if (frames.selectorStringsCount[o.payload[owner]] != 0) return _abandon(capture);
      frames.selectorStringsFirst[o.payload[owner]] = first;
      frames.selectorStringsCount[o.payload[owner]] = t.selectorString.length - first;
    } else if (identical(capture, _selector)) {
      if (frames.selectorRangesCount[o.payload[owner]] != 0) return _abandon(capture);
      frames.selectorRangesFirst[o.payload[owner]] = first;
      frames.selectorRangesCount[o.payload[owner]] = t.selectorRange.length - first;
    }
  }

  void _abandon(_Capture capture) {
    if (identical(capture, _fontRuns)) t.textRun.length = capture.first;
    if (identical(capture, _selector) && capture.inPool) t.selectorString.length = capture.first;
    if (identical(capture, _selector) && !capture.inPool) t.selectorRange.length = capture.first;
  }

  /// Whether [capture] consumed the record at [offset].
  bool _captured(_Capture capture, Uint8List body, ByteData view, int offset, int lead, int recordLength) {
    final poolRecord = identical(capture, _selector) && capture.inPool && lead == kHeapRecordPrefix;
    final attr = poolRecord ? null : decodeHeapAttrIn(view, body, offset);
    final value = attr?.asInt;
    if (poolRecord || (identical(capture, _selector) && capture.inPool)) {
      var from = offset + (poolRecord ? 3 : 2), to = from;
      if (poolRecord) {
        if (from > body.length) return false;
        to = from + body[offset + 2];
        if (to - offset > recordLength || to > body.length) return false;
      } else {
        if (attr == null || value == null) return false;
        to = from + (heapAttrScalarBytes(attr.width) ?? 0);
        while (from < to && body[from] == 0) {
          from++;
        }
      }
      final row = t.selectorString.add();
      t.selectorString.textAt[row] = _strings.add(body, from, to);
      t.selectorString.textLen[row] = to - from;
      return true;
    }
    if (attr == null || value == null || (!identical(capture, _arrayIndex) && capture.entry < 0)) return false;
    final tag = attr.rawTag, entry = capture.entry;
    if (identical(capture, _arrayIndex)) {
      if (tag != HeapAttribute.arrayElemValue.raw) return false;
      t.object.arrayIndex[capture.owner] = value;
      t.object.present[capture.owner] |= ObjectField.arrayIndex.bit;
    } else if (identical(capture, _fontRuns)) {
      if (tag != FontRunAttr.start.raw && tag != FontRunAttr.fontId.raw) return false;
      (tag == FontRunAttr.start.raw ? t.textRun.start : t.textRun.fontId)[entry] = value;
    } else if (tag == SelectorRangeAttr.low.raw) {
      t.selectorRange.low[entry] = _signedAtWidth(value, attr.width);
    } else if (tag == SelectorRangeAttr.high.raw) {
      t.selectorRange.high[entry] = _signedAtWidth(value, attr.width);
    } else if (tag == SelectorRangeAttr.lowBound.raw) {
      t.selectorRange.lowBound[entry] = value;
    } else if (tag == SelectorRangeAttr.highBound.raw) {
      t.selectorRange.highBound[entry] = value;
    } else if (tag == SelectorRangeAttr.frame.raw) {
      t.selectorRange.frame[entry] = value;
    } else {
      return false;
    }
    return true;
  }

  /// Replays [body] (the section payload including its length word) into the tables.
  void heap(Uint8List body, HeapKind kind, int sectionRow) {
    final o = t.object;
    final bd = kind == HeapKind.blockDiagram;
    final attributeRaws = _attributesOf[kind.index];
    final reading = _reading;
    final active = _active;
    final length = body.length;
    final view = ByteData.sublistView(body);
    final firstObject = o.length;
    var depth = 0;
    var next = 4;
    while (next < length) {
      final offset = next;
      final step = recordSkip(body, offset);
      if (step == null || offset + step > length) break;
      next = offset + step;
      final lead = body[offset];
      final cur = depth == 0 ? -1 : _scopeRow[depth - 1];
      final headerLength = isHeapObjectHeaderLead(lead) ? heapObjectHeaderLength(body, offset) : 0;
      if (headerLength != 0) {
        final row = o.add();
        final classCode = heapObjectHeaderKind(body, offset);
        o.oid[row] = heapObjectHeaderOid(body, offset, headerLength);
        o.classCode[row] = classCode;
        o.offset[row] = offset;
        o.parent[row] = cur;
        o.payload[row] = bd
            ? BdPayload.allocate(t, BdObjectClass.fromCode(classCode))
            : FpPayload.allocate(t, FpObjectClass.fromCode(classCode));
        if (row >= _originTop.length) {
          _originTop = Int32List(o.oid.length)..setRange(0, row, _originTop);
          _originLeft = Int32List(o.oid.length)..setRange(0, row, _originLeft);
        }
        _originTop[row] = cur < 0 ? 0 : _originTop[cur];
        _originLeft[row] = cur < 0 ? 0 : _originLeft[cur];
        _push(depth++, row, _objectScope);
        continue;
      }
      if (isHeapGroupOpenLead(lead) && offset + 4 <= length && isHeapTypeTag(body[offset + 3])) {
        final groupTag = body[offset + 1];
        _push(depth++, cur, groupTag);
        for (var i = 0; i < active.length; i++) {
          active[i].depth++;
          _openCapture(active[i], groupTag);
        }
        if (cur < 0) continue;
        _Capture? capture;
        var inPool = false;
        if (groupTag == HeapGroupTag.fontRunList.tag) {
          capture = _fontRuns;
        } else if (bd &&
            o.classCode[cur] == BdObjectClass.caseStructure.code &&
            kViSelectorGroupTags.contains(groupTag)) {
          capture = _selector;
          inPool = groupTag == HeapGroupTag.selectorStringPool.tag;
        } else if (bd && groupTag == HeapGroupTag.arrayIndex.tag && o.classCode[cur] == BdObjectClass.array.code) {
          capture = _arrayIndex;
        }
        if (capture == null || capture.owner >= 0) continue;
        capture
          ..owner = cur
          ..depth = 1
          ..entry = -1
          ..inPool = inPool
          ..first = identical(capture, _fontRuns)
              ? t.textRun.length
              : inPool
              ? t.selectorString.length
              : t.selectorRange.length;
        active.add(capture);
        continue;
      }
      if (isHeapGroupCloseLead(lead)) {
        if (depth == 0) continue;
        depth--;
        if (_scopeTag[depth] == _objectScope) {
          if (_scopeRow[depth] >= 0) o.end[_scopeRow[depth]] = next;
          continue;
        }
        for (var i = 0; i < active.length; i++) {
          final capture = active[i];
          capture.depth--;
          _closeCapture(capture);
          if (capture.depth == 0) {
            capture.owner = -1;
            active.removeAt(i--);
          }
        }
        continue;
      }
      if (cur < 0) continue;
      var consumed = false;
      for (var i = 0; i < active.length; i++) {
        if (active[i].owner == cur && _captured(active[i], body, view, offset, lead, step)) {
          consumed = true;
          break;
        }
      }
      if (consumed) continue;
      if (lead == kHeapRecordPrefix) {
        final opcode = HeapOpcode.fromByte(body[offset + 1]);
        final start = offset + (body[offset + 2] == 0xff ? 5 : 3);
        final end = offset + step;
        switch (opcode) {
          case HeapOpcode.bounds:
            if (o.present[cur] & ObjectField.bounds.bit == 0 && end - start == 8) {
              final top = view.getInt16(start), left = view.getInt16(start + 2);
              final bottom = view.getInt16(start + 4), right = view.getInt16(start + 6);
              o.boundsTop[cur] = top;
              o.boundsLeft[cur] = left;
              o.boundsBottom[cur] = bottom;
              o.boundsRight[cur] = right;
              o.boundsOffset[cur] = start;
              final absTop = _originTop[cur] += top, absLeft = _originLeft[cur] += left;
              o.absBoundsTop[cur] = absTop;
              o.absBoundsLeft[cur] = absLeft;
              o.absBoundsBottom[cur] = absTop + bottom - top;
              o.absBoundsRight[cur] = absLeft + right - left;
              o.present[cur] |= ObjectField.bounds.bit | ObjectField.boundsRecord.bit | ObjectField.absBounds.bit;
            }
          case HeapOpcode.caption:
            if (o.present[cur] & ObjectField.label.bit == 0) {
              final at = _putText(body, start, end);
              if (at >= 0) {
                o.labelAt[cur] = at;
                o.labelLen[cur] = _strings.length - at;
                o.labelOffset[cur] = offset;
                o.labelLength[cur] = step;
                o.present[cur] |= ObjectField.label.bit | ObjectField.labelRecord.bit;
              }
            }
          case HeapOpcode.size:
            o.termCount[cur]++;
          case HeapOpcode.formatString:
            if (o.typeEvidence[cur] & TypeEvidence.numeric.bit == 0) {
              o.typeEvidence[cur] |= typeEvidenceOfFormat(body, start, end);
            }
          case HeapOpcode.stringTable:
            o.typeEvidence[cur] |= TypeEvidence.enumRing.bit;
            if (o.itemsCount[cur] == 0) _items(cur, body, start, end);
          case HeapOpcode.description:
            if (o.present[cur] & ObjectField.helpText.bit == 0) {
              final text = heapDescriptionText(Uint8List.sublistView(body, start, end));
              if (text != null) {
                o.helpTextAt[cur] = _putString(text);
                o.helpTextLen[cur] = text.length;
                o.present[cur] |= ObjectField.helpText.bit;
              }
            }
          case HeapOpcode.path:
            o.typeEvidence[cur] |= TypeEvidence.path.bit;
            if (bd && o.classCode[cur] == BdObjectClass.callLibrary.code) {
              final call = t.bdForeignCall, row = o.payload[cur];
              if (call.present[row] & BdForeignCallField.libraryPath.bit == 0) {
                final path = heapRecordPath(Uint8List.sublistView(body, start, end));
                if (path != null) {
                  call.libraryPathAt[row] = _putString(path);
                  call.libraryPathLen[row] = path.length;
                  call.present[row] |= BdForeignCallField.libraryPath.bit;
                }
              }
            }
          case HeapOpcode.symbolName:
            o.typeEvidence[cur] |= TypeEvidence.clnNode.bit;
            if (bd && o.classCode[cur] == BdObjectClass.callLibrary.code) {
              final call = t.bdForeignCall, row = o.payload[cur];
              if (call.present[row] & BdForeignCallField.entryPoint.bit == 0) {
                final at = _putText(body, start, end);
                if (at >= 0) {
                  call.entryPointAt[row] = at;
                  call.entryPointLen[row] = _strings.length - at;
                  call.present[row] |= BdForeignCallField.entryPoint.bit;
                }
              }
            }
          case HeapOpcode.plotName:
            if (!bd && o.classCode[cur] == FpObjectClass.graph.code) {
              final at = _putText(body, start, end);
              if (at >= 0) {
                final names = t.plotName, row = names.add(), graph = o.payload[cur];
                names.owner[row] = graph;
                names.textAt[row] = at;
                names.textLen[row] = _strings.length - at;
                t.fpGraph.plotNamesCount[graph]++;
              }
            }
          default:
            break;
        }
      } else if (lead & 0xfc == 0x14) {
        if (offset + 6 <= length && body[offset + 2] == 0x01 && body[offset + 3] == 0xfd) {
          final wide = (body[offset + 4] & 0x80) != 0;
          if (!wide || offset + 10 <= length) {
            final ref = t.ref, row = ref.add();
            ref.owner[row] = cur;
            ref.kind[row] = heapRawId(lead, body[offset + 1]);
            ref.target[row] = wide ? view.getUint32(offset + 6) : view.getUint16(offset + 4);
            o.refsCount[cur]++;
          }
        }
      } else if (offset + 1 < length && attributeRaws[heapRawId(lead, body[offset + 1])]) {
        final attribute = HeapAttribute.fromRaw(heapRawId(lead, body[offset + 1]));
        final lo = lead & 0xf, hi = lead >> 4;
        final scalarBytes = hi >> 1;
        if ((lo == 4 || lo == 5 || lo == 6) &&
            (hi == 2 || hi == 4 || hi == 6 || hi == 8) &&
            offset + 2 + scalarBytes <= length &&
            attribute != HeapAttribute.shortText &&
            attribute != HeapAttribute.constValue &&
            attribute != HeapAttribute.formatStyle) {
          reading.scalar(
            switch (hi) {
              2 => body[offset + 2],
              4 => view.getUint16(offset + 2),
              6 => (view.getUint16(offset + 2) << 8) | body[offset + 4],
              _ => view.getUint32(offset + 2),
            },
            scalarBytes,
            offset,
          );
        } else {
          final attr = decodeHeapAttrIn(view, body, offset);
          if (attr == null) continue;
          reading.decoded(attr, offset);
        }
        _attribute(cur, attribute, reading, body, bd);
      }
    }

    for (final capture in active) {
      _abandon(capture);
      capture.owner = -1;
    }
    active.clear();
    for (var row = firstObject; row < o.length; row++) {
      if (o.end[row] == 0) o.end[row] = length;
    }
    final heaps = t.heap, heapRow = heaps.add();
    heaps.section[heapRow] = sectionRow;
    heaps.kind[heapRow] = kind.index;
    heaps.objectsFirst[heapRow] = firstObject;
    heaps.objectsCount[heapRow] = o.length - firstObject;
  }

  static bool _claim(Uint32List present, int row, int bit) {
    if (present[row] & bit != 0) return false;
    present[row] |= bit;
    return true;
  }

  void _optional(Uint32List column, int cur, ObjectField field, int? value) {
    if (value != null && _claim(t.object.present, cur, field.bit)) column[cur] = value;
  }

  void _attribute(int cur, HeapAttribute attribute, _AttrReading reading, Uint8List body, bool bd) {
    final o = t.object;
    final payload = o.payload[cur];
    final classCode = o.classCode[cur];
    switch (attribute) {
      case HeapAttribute.typeDescIndex:
        _optional(o.typeDescIdx, cur, ObjectField.typeDescIdx, reading.asInt);
      case HeapAttribute.objFlags:
        _optional(o.objFlags, cur, ObjectField.objFlags, reading.asInt);
      case HeapAttribute.backgroundColor:
        _optional(o.bgRgb, cur, ObjectField.bgRgb, reading.rgb);
      case HeapAttribute.fgColor:
        _optional(o.fgRgb, cur, ObjectField.fgRgb, reading.rgb);
      case HeapAttribute.contentColor:
        _optional(o.contentRgb, cur, ObjectField.contentRgb, reading.rgb);
      case HeapAttribute.cosmColorB:
        final textLabel = classCode == (bd ? BdObjectClass.textLabel.code : FpObjectClass.textLabel.code);
        if (textLabel) _optional(o.labelModeWord, cur, ObjectField.labelModeWord, reading.asInt);
      case HeapAttribute.shortText:
        final text = reading.asciiText;
        if (text != null && text.length == reading.scalarBytes && _claim(o.present, cur, ObjectField.label.bit)) {
          o.labelAt[cur] = _putString(text);
          o.labelLen[cur] = text.length;
        }
      case HeapAttribute.formatStyle:
        final at = reading.flatStart(body), len = at < 0 ? 0 : reading.flatLength;
        if (len != 0 && body[at] == 0x25 && allPrintable(body, at, at + len)) {
          if (!_claim(o.present, cur, ObjectField.displayFormat.bit)) return;
          o.displayFormatAt[cur] = _strings.add(body, at, at + len);
          o.displayFormatLen[cur] = len;
        }
      case HeapAttribute.termBounds:
        final rect = reading.asRect;
        if (rect != null && _claim(o.present, cur, ObjectField.termBounds.bit)) {
          o.termBoundsTop[cur] = rect.top;
          o.termBoundsLeft[cur] = rect.left;
          o.termBoundsBottom[cur] = rect.bottom;
          o.termBoundsRight[cur] = rect.right;
        }
      case HeapAttribute.termBMPs:
        _optional(o.termBmp, cur, ObjectField.termBmp, reading.asInt);
      case HeapAttribute.structColor || HeapAttribute.borderColor:
        _optional(o.chromeRgb, cur, ObjectField.chromeRgb, reading.rgb);
      case HeapAttribute.conNum:
        if (classCode == FpObjectClass.dco.code) _optional(o.conNum, cur, ObjectField.conNum, reading.asInt);
      case HeapAttribute.constValue:
        if (classCode != BdObjectClass.constant.code) return;
        final constant = t.bdConstant, text = reading.asString;
        if (text != null && text.isNotEmpty && _claim(constant.present, payload, BdConstantField.text.bit)) {
          constant.textAt[payload] = _putString(text);
          constant.textLen[payload] = text.length;
        }
        if (constant.present[payload] & BdConstantField.raw.bit != 0) return;
        constant.scalar[payload] = reading.scalarBytes != null ? 1 : 0;
        if (reading.flatStart(body) < 0) return;
        constant.rawAt[payload] = reading.flatStart(body);
        constant.rawLen[payload] = reading.flatLength;
        constant.present[payload] |= BdConstantField.raw.bit;
      case HeapAttribute.primResID:
        final primitive = t.bdPrimitive, id = reading.asInt;
        if (classCode != BdObjectClass.primitive.code || reading.scalarBytes != 2 || id == null) return;
        if (_claim(primitive.present, payload, BdPrimitiveField.primResId.bit)) primitive.primResId[payload] = id;
      case HeapAttribute.dIdx:
        final frames = t.bdFrames, index = reading.asInt;
        if (!BdPayload.hasFrames(classCode) || index == null) return;
        if (_claim(frames.present, payload, BdFramesField.dIdx.bit)) frames.dIdx[payload] = index;
      case HeapAttribute.selectDefaultCase:
        final frames = t.bdFrames, frame = reading.asInt;
        if (classCode != BdObjectClass.caseStructure.code || frame == null || frame == kViNoDefaultFrame) return;
        if (_claim(frames.present, payload, BdFramesField.defaultFrame.bit)) frames.defaultFrame[payload] = frame;
      case HeapAttribute.compressedWireTable:
        final signal = t.bdSignal, at = reading.flatStart(body);
        if (classCode != BdObjectClass.signal.code || at < 0) return;
        if (!_claim(signal.present, payload, BdSignalField.wireTable.bit)) return;
        signal.wireTableAt[payload] = at;
        signal.wireTableLen[payload] = reading.flatLength;
      case HeapAttribute.lastSignalKind:
        final signal = t.bdSignal, word = reading.asInt;
        if (classCode != BdObjectClass.signal.code || word == null || word > 0xffff) return;
        if (_claim(signal.present, payload, BdSignalField.lastSignalKind.bit)) signal.lastSignalKind[payload] = word;
      case HeapAttribute.stdNumMin || HeapAttribute.stdNumMax:
        final range = t.fpNumericRange, value = reading.asDouble;
        final min = attribute == HeapAttribute.stdNumMin;
        if (!FpPayload.hasNumericRange(classCode) || value == null) return;
        if (_claim(range.present, payload, (min ? FpNumericRangeField.min : FpNumericRangeField.max).bit)) {
          (min ? range.min : range.max)[payload] = value;
        }
      case HeapAttribute.plotColor:
        final rgb = reading.rgb;
        if (classCode != FpObjectClass.graph.code || rgb == null) return;
        final colors = t.plotColor, row = colors.add();
        colors.owner[row] = payload;
        colors.rgb[row] = rgb;
        t.fpGraph.plotColorsCount[payload]++;
      default:
        break;
    }
  }
}
