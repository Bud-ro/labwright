import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'lv_type.dart';
import 'numeric.dart';

abstract final class LvRuntimeType {
  static const String error = 'LvError';

  static const String clearedError = '$error.none';

  static const String path = 'LvPath';

  static const String refnum = 'LvRefnum';

  static const String notARefnum = '$refnum.none';

  static const String variant = 'LvVariant';

  static const String timestamp = 'LvTimestamp';

  static const String timestampEpoch = '$timestamp.epoch';

  static const String arrayNd = 'LvArrayNd';

  static const String anonymousEnum = 'LvEnum';
}

enum LvCarrier {
  voidValue('void'),
  boolean('bool'),
  text('String'),
  integer('int'),
  float('double'),
  error(LvRuntimeType.error, runtime: true),
  path(LvRuntimeType.path, runtime: true),
  refnum(LvRuntimeType.refnum, runtime: true),
  variant(LvRuntimeType.variant, runtime: true),
  timestamp(LvRuntimeType.timestamp, runtime: true),
  nominal(null),
  compound(null);

  const LvCarrier(this.dartType, {this.runtime = false});

  final String? dartType;

  final bool runtime;
}

extension LvNumericCarrier on LvNumericKind {
  LvCarrier get carrier => isFloat ? LvCarrier.float : LvCarrier.integer;
}

final Set<String> kLvReservedTypeNames = {
  ...kLvRuntimeDeclaredTypes,
  LvRuntimeType.anonymousEnum,
  for (final kind in LvNumericKind.values) kind.typedListType,
  'BigInt',
  'Function',
  'Iterable',
  'List',
  'Map',
  'Never',
  'Null',
  'Object',
  'Record',
  'Set',
  'String',
  'Type',
};

const Set<String> kLvRuntimeDeclaredTypes = {
  LvRuntimeType.error,
  LvRuntimeType.path,
  LvRuntimeType.refnum,
  LvRuntimeType.variant,
  LvRuntimeType.arrayNd,
};

bool lvTypeNeedsRuntime(LvTypeMapping type) => type._namesRuntimeType || (type.carrier?.runtime ?? false);

bool lvTypeNeedsTypedData(LvTypeMapping type) => type._namesTypedData;

enum LvMapStatus { mapped, internal, unmapped }

const Map<LwTypeCode, String> kInternalTypeCodes = {
  LwTypeCode.function: 'connector-pane signature, not a value',
  LwTypeCode.polyVi: 'polymorphic-VI reference, not a value',
  LwTypeCode.block: 'data-space storage block',
  LwTypeCode.typeBlock: 'data-space storage block',
  LwTypeCode.voidBlock: 'data-space storage block',
  LwTypeCode.alignedBlock: 'data-space storage block',
  LwTypeCode.repeatedBlock: 'data-space storage block',
  LwTypeCode.alignmentMarker: 'data-space alignment marker',
  LwTypeCode.ptr: 'reference that flattens to zero bytes',
  LwTypeCode.ptrTo: 'pointer-to-type, a Call Library parameter mode',
  LwTypeCode.arrayDataPointer: 'array-data pointer, a Call Library parameter mode',
};

const Map<LwTypeCode, String> kUnmappedTypeCodes = {
  LwTypeCode.ext: 'x87 80-bit extended float; Dart has no wider-than-binary64 float, so any mapping loses precision',
  LwTypeCode.complexSgl: 'complex pair; no Dart complex type and no decided (re, im) representation',
  LwTypeCode.complexDbl: 'complex pair; no Dart complex type and no decided (re, im) representation',
  LwTypeCode.complexExt: 'complex pair of 80-bit extended floats',
  LwTypeCode.fixedPoint: 'fixed-point numeric; the descriptor\'s word length / integer word length are not decoded',
  LwTypeCode.complexFixedPoint: 'complex fixed-point numeric; the descriptor\'s scaling is not decoded',
  LwTypeCode.picture: 'LabVIEW picture (a draw-op list); the op stream is not decoded',
  LwTypeCode.tag: 'tag type; the fixed record after its sentinel is not decoded',
  LwTypeCode.subString: 'substring view; whether it carries an offset/length into another string is not decoded',
  LwTypeCode.subArray: 'sub-array view; its interior is a dim count and element index with no bounds, not decoded',
  LwTypeCode.measureData: 'waveform / digital-waveform; the subkind word is decoded but its layout is not',
  LwTypeCode.unitSgl: 'physical-unit float; the unit exponent vector is not decoded',
  LwTypeCode.unitDbl: 'physical-unit float; the unit exponent vector is not decoded',
  LwTypeCode.unitExt: 'physical-unit extended float; the unit exponent vector is not decoded',
  LwTypeCode.unitComplexSgl: 'physical-unit complex float; the unit exponent vector is not decoded',
  LwTypeCode.unitComplexDbl: 'physical-unit complex float; the unit exponent vector is not decoded',
  LwTypeCode.unitComplexExt: 'physical-unit complex float; the unit exponent vector is not decoded',
  LwTypeCode.set: 'uncatalogued type code adjacent to refnum (0x70); its descriptor interior is not decoded',
  LwTypeCode.map: 'uncatalogued type code adjacent to refnum (0x70); its descriptor interior is not decoded',
};

const String kRefnumSubtypeNote = 'refnum reference class is not decoded; all refnums share one opaque handle';

const Set<LwTypeCode> kStructuralTypeCodes = {
  LwTypeCode.voidType,
  LwTypeCode.boolean,
  LwTypeCode.booleanU16,
  LwTypeCode.string,
  LwTypeCode.cString,
  LwTypeCode.pascalString,
  LwTypeCode.path,
  LwTypeCode.variant,
  LwTypeCode.refnum,
  LwTypeCode.enumU8,
  LwTypeCode.enumU16,
  LwTypeCode.enumU32,
  LwTypeCode.array,
  LwTypeCode.cluster,
  LwTypeCode.typeDef,
};

bool lvTypeCodeIsAccountedFor(int rawCode) {
  final code = LwTypeCode.of(rawCode);
  return LvNumericKind.ofCode(code) != null ||
      kStructuralTypeCodes.contains(code) ||
      kInternalTypeCodes.containsKey(code) ||
      kUnmappedTypeCodes.containsKey(code);
}

class LvDeclField {
  const LvDeclField({required this.label, required this.type});

  final String? label;

  final LvTypeMapping type;
}

class LvTypeDecl {
  const LvTypeDecl.cluster({
    required this.name,
    required this.label,
    required this.fields,
    this.qualifiedName = const [],
  }) : items = const [],
       isEnum = false;

  const LvTypeDecl.enumeration({
    required this.name,
    required this.label,
    required this.items,
    this.qualifiedName = const [],
  }) : fields = const [],
       isEnum = true;

  final String name;

  final String? label;

  /// The typedef control this declares, `Lib.lvlib`, `Class.lvclass`, `Name.ctl`; empty for a
  /// type declared from a cluster or enum label.
  final List<String> qualifiedName;

  /// The name the declaration asks for before the registry disambiguates it.
  String get preferredName => qualifiedName.isNotEmpty
      ? lvClassName(qualifiedName.last.replaceAll(RegExp(r'\.\w+$'), ''))
      : label == null
      ? LvRuntimeType.anonymousEnum
      : lvClassName(label!);

  final List<LvDeclField> fields;

  final List<String> items;

  final bool isEnum;

  String? get undeclarable => isEnum && items.isEmpty
      ? 'the enum descriptor\'s item labels did not decode, so its Dart enum would have no members'
      : null;

  Iterable<LvTypeDecl> get dependencies sync* {
    for (final field in fields) {
      yield* field.type.declarations;
    }
  }
}

class LvDeclarations {
  final Map<String, LvTypeDecl> _bySignature = <String, LvTypeDecl>{};
  final Set<String> _taken = <String>{};

  Iterable<LvTypeDecl> get all => _bySignature.values;

  LvTypeDecl allocate(String preferred, String signature, LvTypeDecl Function(String name) build) {
    if (_bySignature[signature] case final existing?) return existing;
    var name = preferred;
    for (var index = 2; kLvReservedTypeNames.contains(name) || _taken.contains(name); index++) {
      name = '$preferred$index';
    }
    _taken.add(name);
    return _bySignature[signature] = build(name);
  }
}

class LvTypeMapping {
  const LvTypeMapping.mapped(LvCarrier this.carrier, {this.numeric, this.note})
    : status = LvMapStatus.mapped,
      _source = null,
      _namesRuntimeType = false,
      _namesTypedData = false,
      unmappedCode = null,
      declarations = const [],
      fields = const [];

  LvTypeMapping.compound(
    String this._source, {
    required bool namesRuntimeType,
    required bool namesTypedData,
    this.note,
    this.declarations = const [],
    this.fields = const [],
  }) : status = LvMapStatus.mapped,
       carrier = LvCarrier.compound,
       numeric = null,
       _namesRuntimeType = namesRuntimeType,
       _namesTypedData = namesTypedData,
       unmappedCode = null;

  LvTypeMapping.array(LvTypeMapping element, int dimCount)
    : this.compound(
        lvArrayDartType(element, dimCount),
        namesRuntimeType: dimCount > 1 || lvTypeNeedsRuntime(element),
        namesTypedData: element.numeric != null || lvTypeNeedsTypedData(element),
        declarations: element.declarations,
      );

  LvTypeMapping.nominal(LvTypeDecl declaration, {this.note})
    : status = LvMapStatus.mapped,
      carrier = LvCarrier.nominal,
      _source = declaration.name,
      _namesRuntimeType = false,
      _namesTypedData = false,
      numeric = null,
      unmappedCode = null,
      declarations = [declaration],
      fields = const [];

  const LvTypeMapping.internal(this.note)
    : status = LvMapStatus.internal,
      carrier = null,
      _source = null,
      _namesRuntimeType = false,
      _namesTypedData = false,
      numeric = null,
      unmappedCode = null,
      declarations = const [],
      fields = const [];

  const LvTypeMapping.unmapped(this.note, {this.unmappedCode})
    : status = LvMapStatus.unmapped,
      carrier = null,
      _source = null,
      _namesRuntimeType = false,
      _namesTypedData = false,
      numeric = null,
      declarations = const [],
      fields = const [];

  final LvMapStatus status;

  final LvCarrier? carrier;

  final String? _source;

  final bool _namesRuntimeType;

  final bool _namesTypedData;

  String? get dartType => _source ?? carrier?.dartType;

  final LvNumericKind? numeric;

  final String? note;

  final List<LvTypeDecl> declarations;

  /// The members of an anonymous cluster carried as a record, in order; empty for any other
  /// mapping.
  final List<LvDeclField> fields;

  final int? unmappedCode;

  bool get isMapped => status == LvMapStatus.mapped;
}

LvTypeMapping mapLvType(LvType type, [int depth = 0, LvDeclarations? declarations]) {
  if (depth > 16) return const LvTypeMapping.unmapped('type nesting deeper than 16 levels');
  if (kInternalTypeCodes[type.code] case final why?) return LvTypeMapping.internal(why);
  if (type.isTimestamp) {
    return const LvTypeMapping.mapped(LvCarrier.timestamp);
  }
  if (kUnmappedTypeCodes[type.code] case final why?) return LvTypeMapping.unmapped(why, unmappedCode: type.rawCode);
  if (LvNumericKind.ofCode(type.code) case final kind?) {
    return LvTypeMapping.mapped(kind.carrier, numeric: kind);
  }
  switch (type.code) {
    case LwTypeCode.voidType:
      return const LvTypeMapping.mapped(LvCarrier.voidValue);
    case LwTypeCode.boolean:
    case LwTypeCode.booleanU16:
      return const LvTypeMapping.mapped(LvCarrier.boolean);
    case LwTypeCode.string:
    case LwTypeCode.cString:
    case LwTypeCode.pascalString:
      return const LvTypeMapping.mapped(LvCarrier.text, note: kStringEncodingNote);
    case LwTypeCode.path:
      return const LvTypeMapping.mapped(LvCarrier.path);
    case LwTypeCode.variant:
      return const LvTypeMapping.mapped(LvCarrier.variant, note: 'variant payloads are not decoded');
    case LwTypeCode.refnum:
      return const LvTypeMapping.mapped(LvCarrier.refnum, note: kRefnumSubtypeNote);
    case LwTypeCode.enumU8:
    case LwTypeCode.enumU16:
    case LwTypeCode.enumU32:
      return _mapEnum(type, type.label, declarations);
    case LwTypeCode.array:
      return _mapArray(type, depth, declarations);
    case LwTypeCode.cluster:
      return _mapCluster(type, type.label, depth, declarations);
    case LwTypeCode.typeDef:
      return _mapTypeDef(type, depth, declarations);
    default:
      return LvTypeMapping.unmapped(
        'type code 0x${type.rawCode.toRadixString(16)} is not catalogued',
        unmappedCode: type.rawCode,
      );
  }
}

const String kStringEncodingNote = 'byte string carried as Latin-1 code units';

LvTypeMapping _mapArray(LvType type, int depth, LvDeclarations? declarations) {
  final elementType = type.element;
  if (elementType == null) {
    return const LvTypeMapping.unmapped('array element type not recovered from the descriptor');
  }
  final element = mapLvType(elementType, depth + 1, declarations);
  if (element.status == LvMapStatus.internal) {
    return LvTypeMapping.internal('array of a non-value element: ${element.note}');
  }
  if (!element.isMapped) {
    return LvTypeMapping.unmapped('array element is unmapped: ${element.note}', unmappedCode: element.unmappedCode);
  }
  return LvTypeMapping.array(element, type.dimCount);
}

String lvArrayDartType(LvTypeMapping element, int dimCount) {
  final storage = element.numeric?.typedListType ?? 'List<${element.dartType}>';
  return dimCount <= 1 ? storage : '${LvRuntimeType.arrayNd}<$storage>';
}

String lvArrayBuilderType(LvTypeMapping element) => 'List<${element.dartType}>';

String lvArrayFreeze(LvTypeMapping element, String builder) =>
    element.numeric == null ? builder : '${element.numeric!.typedListType}.fromList($builder)';

/// A cluster's members and their mappings, or the mapping that refuses the cluster.
({List<LvType> members, List<LvTypeMapping> mapped, LvTypeMapping? refusal}) _clusterMembers(
  LvType type,
  int depth,
  LvDeclarations? declarations,
) {
  final members = type.members;
  if (type.shape != LwTypeShape.typeCluster || members.length != type.memberCount) {
    return (
      members: members,
      mapped: const [],
      refusal: const LvTypeMapping.unmapped('cluster member indices did not resolve against the pool'),
    );
  }
  final mapped = <LvTypeMapping>[];
  for (final member in members) {
    final field = mapLvType(member, depth + 1, declarations);
    if (field.status == LvMapStatus.internal) {
      return (
        members: members,
        mapped: mapped,
        refusal: LvTypeMapping.internal('cluster holding a non-value member: ${field.note}'),
      );
    }
    if (!field.isMapped) {
      return (
        members: members,
        mapped: mapped,
        refusal: LvTypeMapping.unmapped('cluster member is unmapped: ${field.note}', unmappedCode: field.unmappedCode),
      );
    }
    mapped.add(field);
  }
  return (members: members, mapped: mapped, refusal: null);
}

LvTypeMapping _mapCluster(LvType type, String? label, int depth, LvDeclarations? declarations) {
  if (isLvErrorCluster(type)) return const LvTypeMapping.mapped(LvCarrier.error);
  final (:members, :mapped, :refusal) = _clusterMembers(type, depth, declarations);
  if (refusal != null) return refusal;
  if (label != null && lvClassName(label).isNotEmpty) {
    final className = lvClassName(label);
    final fields = [
      for (var i = 0; i < members.length; i++) LvDeclField(label: members[i].label, type: mapped[i]),
    ];
    final signature =
        'C:$className|${[for (final field in fields) '${field.label ?? ''}:${field.type.dartType}'].join(',')}';
    return LvTypeMapping.nominal(
      (declarations ?? LvDeclarations()).allocate(
        className,
        signature,
        (name) => LvTypeDecl.cluster(name: name, label: label, fields: fields),
      ),
    );
  }
  return LvTypeMapping.compound(
    lvRecordType(members, mapped),
    namesRuntimeType: mapped.any(lvTypeNeedsRuntime),
    namesTypedData: mapped.any(lvTypeNeedsTypedData),
    declarations: [for (final field in mapped) ...field.declarations],
    fields: [for (var i = 0; i < members.length; i++) LvDeclField(label: members[i].label, type: mapped[i])],
  );
}

LvTypeMapping _mapEnum(LvType type, String? label, LvDeclarations? declarations) {
  final items = type.items;
  final stem = label == null ? '' : lvClassName(label);
  final className = stem.isEmpty ? LvRuntimeType.anonymousEnum : stem;
  final signature = 'E:$className|${items.join('\u0000')}';
  return LvTypeMapping.nominal(
    (declarations ?? LvDeclarations()).allocate(
      className,
      signature,
      (name) => LvTypeDecl.enumeration(name: name, label: label, items: items),
    ),
    note: items.isEmpty ? 'enum item labels not recovered, so the enum has no members to declare' : null,
  );
}

String lvRecordType(List<LvType> members, List<LvTypeMapping> mapped) {
  final names = [for (final member in members) lvFieldName(member.label ?? '')];
  final named = names.every((name) => name.isNotEmpty) && names.toSet().length == names.length;
  if (!named) return '(${[for (final field in mapped) field.dartType!].join(', ')})';
  return '({${[for (var i = 0; i < mapped.length; i++) '${mapped[i].dartType} ${names[i]}'].join(', ')}})';
}

LvTypeMapping _mapTypeDef(LvType type, int depth, LvDeclarations? declarations) {
  final base = type.base;
  if (base == null) return const LvTypeMapping.unmapped('typedef base descriptor did not frame');
  final qualified = type.qualifiedName;
  if (qualified.isNotEmpty) {
    final stem = lvClassName(qualified.last.replaceAll(RegExp(r'\.\w+$'), ''));
    if (stem.isNotEmpty && (base.isCluster || _isEnumCode(base.code))) {
      return _mapQualifiedTypeDef(type, base, qualified, stem, depth, declarations);
    }
  }
  final name = type.label;
  if (name != null && lvClassName(name).isNotEmpty) {
    if (base.isCluster) return _mapCluster(base, name, depth + 1, declarations);
    if (_isEnumCode(base.code)) return _mapEnum(base, name, declarations);
  }
  final mapped = mapLvType(base, depth + 1, declarations);
  if (mapped.status == LvMapStatus.internal) return LvTypeMapping.internal('typedef over a non-value: ${mapped.note}');
  if (!mapped.isMapped) {
    return LvTypeMapping.unmapped('typedef base is unmapped: ${mapped.note}', unmappedCode: mapped.unmappedCode);
  }
  return mapped;
}

/// A typedef that names its control file is one nominal type wherever its qualified name
/// appears, `Lib.lvlib`, `Class.lvclass`, `Name.ctl`, however each VI's copy labels it; the
/// first copy a library meets declares it, and a copy whose member types or items differ is a
/// stale save against another version of the control and is refused.
LvTypeMapping _mapQualifiedTypeDef(
  LvType type,
  LvType base,
  List<String> qualified,
  String stem,
  int depth,
  LvDeclarations? declarations,
) {
  final signature = 'T:${qualified.join(':')}';
  final registry = declarations ?? LvDeclarations();
  final label = type.label ?? qualified.last;
  if (base.isCluster) {
    if (isLvErrorCluster(base)) return const LvTypeMapping.mapped(LvCarrier.error);
    final (:members, :mapped, :refusal) = _clusterMembers(base, depth + 1, declarations);
    if (refusal != null) return refusal;
    final fields = [
      for (var i = 0; i < members.length; i++) LvDeclField(label: members[i].label, type: mapped[i]),
    ];
    final declared = registry.allocate(
      stem,
      signature,
      (name) => LvTypeDecl.cluster(name: name, label: label, fields: fields, qualifiedName: qualified),
    );
    final declaredTypes = [for (final field in declared.fields) field.type.dartType];
    final copyTypes = [for (final field in fields) field.type.dartType];
    if (declaredTypes.join(',') != copyTypes.join(',')) {
      return LvTypeMapping.unmapped(
        'typedef ${qualified.join(':')} is saved here with members (${copyTypes.join(', ')}) where '
        'the library declares it with (${declaredTypes.join(', ')}), a stale copy of the control',
      );
    }
    return LvTypeMapping.nominal(declared);
  }
  final items = base.items;
  final declared = registry.allocate(
    stem,
    signature,
    (name) => LvTypeDecl.enumeration(name: name, label: label, items: items, qualifiedName: qualified),
  );
  if (declared.items.join('\u0000') != items.join('\u0000')) {
    return LvTypeMapping.unmapped(
      'typedef ${qualified.join(':')} is saved here with items (${items.join(', ')}) where the '
      'library declares it with (${declared.items.join(', ')}), a stale copy of the control',
    );
  }
  return LvTypeMapping.nominal(
    declared,
    note: items.isEmpty ? 'enum item labels not recovered, so the enum has no members to declare' : null,
  );
}

/// The root class every LabVIEW class descends from, which carries no data.
const List<String> kLvRootClassName = ['LabVIEW Object'];

/// A LabVIEW class object as a Dart class named after the class and holding its own private
/// data cluster's members, one declaration per qualified name; the root class is empty. The
/// class's private data comes from its class file, the typedef the class qualifies in
/// [privateData], and a class not supplied is unmapped.
LvTypeMapping lvClassObjectType(List<String> qualifiedName, RsrcDocument? privateData, LvDeclarations declarations) {
  final signature = 'K:${qualifiedName.join(':')}';
  final stem = lvClassName(qualifiedName.last.replaceAll(RegExp(r'\.\w+$'), ''));
  if (qualifiedName.length == 1 && qualifiedName.single == kLvRootClassName.single) {
    return LvTypeMapping.nominal(
      declarations.allocate(
        'LabViewObject',
        signature,
        (name) =>
            LvTypeDecl.cluster(name: name, label: qualifiedName.single, fields: const [], qualifiedName: qualifiedName),
      ),
    );
  }
  if (privateData == null) {
    return LvTypeMapping.unmapped('the class ${qualifiedName.join(':')} was not supplied to the lowering');
  }
  final classFile = qualifiedName.last;
  LvType? own;
  for (var row = 0; row < privateData.types.length; row++) {
    final type = LvType(privateData, row);
    final components = type.qualifiedName;
    if (type.isTypedef && components.length >= 2 && components[components.length - 2] == classFile) {
      own = type;
      break;
    }
  }
  final base = own?.base;
  if (own == null || base == null || !base.isCluster) {
    return LvTypeMapping.unmapped('the class file of ${qualifiedName.join(':')} holds no private data cluster');
  }
  final (:members, :mapped, :refusal) = _clusterMembers(base, 1, declarations);
  if (refusal != null) return refusal;
  final fields = [for (var i = 0; i < members.length; i++) LvDeclField(label: members[i].label, type: mapped[i])];
  return LvTypeMapping.nominal(
    declarations.allocate(
      stem.isEmpty ? 'LvClass' : stem,
      signature,
      (name) =>
          LvTypeDecl.cluster(name: name, label: own!.label ?? classFile, fields: fields, qualifiedName: qualifiedName),
    ),
  );
}

bool _isEnumCode(LwTypeCode? code) =>
    code == LwTypeCode.enumU8 || code == LwTypeCode.enumU16 || code == LwTypeCode.enumU32;

bool isLvErrorCluster(LvType type) {
  if (type.shape != LwTypeShape.typeCluster || type.memberCount != 3) return false;
  final members = type.members;
  if (members.length != 3) return false;
  const shape = [
    [LwTypeCode.boolean],
    [LwTypeCode.i32, LwTypeCode.u32],
    [LwTypeCode.string],
  ];
  const names = ['status', 'code', 'source'];
  for (var i = 0; i < 3; i++) {
    if (!shape[i].contains(members[i].code)) return false;
    if (members[i].label?.toLowerCase() != names[i]) return false;
  }
  return true;
}

String lvClassName(String raw) {
  final words = raw.split(RegExp(r'[^A-Za-z0-9]+')).where((word) => word.isNotEmpty);
  final joined = words.map((word) => word[0].toUpperCase() + word.substring(1).toLowerCase()).join();
  if (joined.isEmpty) return '';
  return _startsWithDigit(joined) ? 'Lv$joined' : joined;
}

String lvFieldName(String raw) {
  final name = lvClassName(raw);
  if (name.isEmpty) return '';
  final lower = name[0].toLowerCase() + name.substring(1);
  return kLvDartReservedWords.contains(lower) ? '\$$lower' : lower;
}

bool _startsWithDigit(String text) => text.codeUnitAt(0) >= 0x30 && text.codeUnitAt(0) <= 0x39;

const Set<String> kLvDartReservedWords = {
  'assert', 'break', 'case', 'catch', 'class', 'const', 'continue', 'default', 'do', 'else', 'enum', 'extends', //
  'false', 'final', 'finally', 'for', 'if', 'in', 'is', 'new', 'null', 'rethrow', 'return', 'super', 'switch',
  'this', 'throw', 'true', 'try', 'var', 'void', 'while', 'with',
};
