import 'dart:typed_data';

import 'lv_library_file.dart';
import 'lv_values.dart';

/// The properties LabVIEW names `NI.*`, and `NI_IconEditor`, each with its `Type` and the value its
/// text decodes to; any other property stays reachable through [LvProperty].
enum LvKnownProperty<T extends Object> {
  classItemConnectorPane<LvTypePool>(
    'NI.ClassItem.ConnectorPane',
    LvPropertyType.binary,
    _typePool,
    _typePoolText,
  ),
  classItemExecutionSystem<int>('NI.ClassItem.ExecutionSystem', LvPropertyType.integer),
  classItemFlags<int>('NI.ClassItem.Flags', LvPropertyType.integer),
  classItemInvokeUsage<int>('NI.ClassItem.InvokeUsage', LvPropertyType.unsignedInteger),
  classItemIsStaticMethod<bool>('NI.ClassItem.IsStaticMethod', LvPropertyType.boolean),
  classItemMethodScope<int>('NI.ClassItem.MethodScope', LvPropertyType.unsignedInteger),
  classItemMustCallParent<bool>('NI.ClassItem.MustCallParent', LvPropertyType.boolean),
  classItemMustOverride<bool>('NI.ClassItem.MustOverride', LvPropertyType.boolean),
  classItemPriority<int>('NI.ClassItem.Priority', LvPropertyType.integer),
  classItemPropertyLongName<String>('NI.ClassItem.Property.LongName', LvPropertyType.string),
  classItemPropertyShortName<String>('NI.ClassItem.Property.ShortName', LvPropertyType.string),
  classItemPropertySortKey<int>('NI.ClassItem.Property.SortKey', LvPropertyType.integer),
  classItemState<int>('NI.ClassItem.State', LvPropertyType.integer),
  disk<bool>('NI.DISK', LvPropertyType.boolean),
  allSaveVersion<String>('NI.LV.All.SaveVersion', LvPropertyType.string),
  allSourceOnly<bool>('NI.LV.All.SourceOnly', LvPropertyType.boolean),
  classNameVisibleInProbe<bool>('NI.LVClass.ClassNameVisibleInProbe', LvPropertyType.boolean),
  coreWirePen<LvWirePen>('NI.LVClass.CoreWirePen', LvPropertyType.binary, _wirePen, _wirePenText),
  dataValRefToSelfLimitedLibFlag<bool>('NI.LVClass.DataValRefToSelfLimitedLibFlag', LvPropertyType.boolean),
  edgeWirePen<LvWirePen>('NI.LVClass.EdgeWirePen', LvPropertyType.binary, _wirePen, _wirePenText),

  /// A class's private data control, a whole RSRC control file.
  flattenedPrivateDataCtl<LvRsrcFile>(
    'NI.LVClass.FlattenedPrivateDataCTL',
    LvPropertyType.binary,
    _rsrcFile,
    _rsrcFileText,
  ),
  geneology<LvGeneology>('NI.LVClass.Geneology', LvPropertyType.xml, LvGeneology.parse, _geneologyText),
  isInterface<bool>('NI.LVClass.IsInterface', LvPropertyType.boolean),
  isTransferClass<bool>('NI.LVClass.IsTransferClass', LvPropertyType.boolean),
  lowestCompatibleVersion<String>('NI.LVClass.LowestCompatibleVersion', LvPropertyType.string),
  parentClassLinkInfo<LvClassLink>(
    'NI.LVClass.ParentClassLinkInfo',
    LvPropertyType.binary,
    _classLink,
    _classLinkText,
  ),
  libContainingLib<String>('NI.Lib.ContainingLib', LvPropertyType.string),
  libContainingLibPath<String>('NI.Lib.ContainingLibPath', LvPropertyType.string),
  libDescription<String>('NI.Lib.Description', LvPropertyType.string),
  libFriendGuid<String>('NI.Lib.FriendGUID', LvPropertyType.string),
  libHelpPath<String>('NI.Lib.HelpPath', LvPropertyType.string),
  libIcon<LvIcon>('NI.Lib.Icon', LvPropertyType.binary, _icon, _iconText),
  libLocalName<String>('NI.Lib.LocalName', LvPropertyType.string),
  libSourceVersion<int>('NI.Lib.SourceVersion', LvPropertyType.integer),
  libVersion<String>('NI.Lib.Version', LvPropertyType.string),
  libItemPropIdentifier<String>('NI.LibItem.Prop.Identifier', LvPropertyType.string),
  libItemPropLocalizedLongName<String>('NI.LibItem.Prop.Localized.LongName', LvPropertyType.string),
  libItemScope<int>('NI.LibItem.Scope', LvPropertyType.integer),
  preserveRelativePath<bool>('NI.PreserveRelativePath', LvPropertyType.boolean),
  projectDescription<String>('NI.Project.Description', LvPropertyType.string),
  projectSaveVersion<String>('NI.Project.SaveVersion', LvPropertyType.string),
  sortType<int>('NI.SortType', LvPropertyType.integer),
  xClassFlags<int>('NI.XClass.Flags', LvPropertyType.integer),
  xItemDeclaredLeakProof<bool>('NI.XItem.DeclaredLeakProof', LvPropertyType.boolean),
  xItemExpress<bool>('NI.XItem.Express', LvPropertyType.boolean),
  xItemName<String>('NI.XItem.Name', LvPropertyType.string),
  xItemSupportsFatalErrorOut<bool>('NI.XItem.SupportsFatalErrorOut', LvPropertyType.boolean),
  iconEditor<LvIconEditorData>('NI_IconEditor', LvPropertyType.string, LvIconEditorData.parse, _iconEditorText);

  const LvKnownProperty(this.name, this.type, [this._decode, this._encode]);
  final String name;
  final LvPropertyType<Object> type;
  final T Function(String text)? _decode;
  final String Function(T value, LvVersion version)? _encode;
  static final Map<String, LvKnownProperty<Object>> _byName = {for (final known in values) known.name: known};
  static LvKnownProperty<Object>? of(String name) => _byName[name];
  T decode(String text) => _decode?.call(text) ?? type.decode(text) as T;

  /// [value]'s text; a flattened value carries [version].
  String encode(T value, LvVersion version) => _encode?.call(value, version) ?? type.encode(value);
}

Uint8List _byteArray(String text) =>
    LvVariant.parseText(text).byteArray ?? (throw const FormatException('a Bin property that is not a byte array'));
String _byteArrayText(Uint8List bytes, LvVersion version) => LvVariant.byteArray(version, bytes).toText();
LvTypePool _typePool(String text) {
  final variant = LvVariant.parseText(text);
  return lvTypePoolOf(
    variant.byteArray ?? (throw const FormatException('a Bin property that is not a byte array')),
    variant.version,
  );
}

String _typePoolText(LvTypePool value, LvVersion version) => _byteArrayText(value.bytes, version);
LvRsrcFile _rsrcFile(String text) => LvRsrcFile(_byteArray(text));
String _rsrcFileText(LvRsrcFile value, LvVersion version) => _byteArrayText(value.bytes, version);
LvWirePen _wirePen(String text) => LvWirePen.parse(_byteArray(text));
String _wirePenText(LvWirePen value, LvVersion version) => _byteArrayText(value.toBytes(), version);
LvClassLink _classLink(String text) => LvClassLink.parse(_byteArray(text));
String _classLinkText(LvClassLink value, LvVersion version) => _byteArrayText(value.toBytes(), version);
LvIcon _icon(String text) => LvIcon.parse(_byteArray(text));
String _iconText(LvIcon value, LvVersion version) => _byteArrayText(value.toBytes(), version);
String _geneologyText(LvGeneology value, LvVersion version) => value.text;
String _iconEditorText(LvIconEditorData value, LvVersion version) => value.text;
