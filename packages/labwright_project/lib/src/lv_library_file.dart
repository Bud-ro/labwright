import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'lv_flattened_text.dart';

/// The kinds of XML file LabVIEW keeps a library or a project in, by extension.
enum LvLibraryKind {
  library('lvlib', 'Library'),
  lvClass('lvclass', 'LVClass'),
  xControl('xctl', 'XControl'),
  xNode('xnode', 'XNode'),
  project('lvproj', 'Project');

  const LvLibraryKind(this.extension, this.rootElement);
  final String extension;

  /// The document's root element name.
  final String rootElement;
  static LvLibraryKind? ofPath(String path) {
    final dot = path.lastIndexOf('.');
    if (dot < 0) return null;
    final extension = path.substring(dot + 1).toLowerCase();
    for (final kind in values) {
      if (kind.extension == extension) return kind;
    }
    return null;
  }
}

/// An `Item`'s `Type` attribute.
enum LvItemType {
  abilityVi('Ability VI'),
  build('Build'),
  classPrivateData('Class Private Data'),
  dependencies('Dependencies'),
  document('Document'),
  exe('EXE'),
  folder('Folder'),

  /// A library the owning class names as a friend, by its qualified name joined with `:`.
  friendedLibrary('Friended Library', isReference: true),
  friendsList('Friends List'),
  iioLadderDiagram('IIO Ladder Diagram'),
  installer('Installer'),
  library('Library', isLibrary: true),
  lvClass('LVClass', isLibrary: true),
  methodVi('Method VI'),
  myComputer('My Computer'),
  packedLibrary('Packed Library'),

  /// The class the owning class inherits from, by its qualified name joined with `:`.
  parent('Parent', isReference: true),
  parentLibraries('Parent Libraries'),
  propertyDefinition('Property Definition'),
  propertyFolder('Property Folder'),
  propertyVi('Property VI'),
  rtMyRio('RT myRIO'),

  /// A build specification under a real-time target, its type named by a GUID.
  rtBuildSpecification('{69A947D5-514E-4E75-818E-69657C0547D8}'),
  sourceDistribution('Source Distribution'),
  vi('VI'),
  xControl('XControl', isLibrary: true),
  zipFile('Zip File'),

  /// A type not listed here; the item's [LvLibraryItem.typeName] holds it.
  unknown('');

  const LvItemType(this.text, {this.isLibrary = false, this.isReference = false});
  final String text;

  /// Whether the item is a library file whose members' qualified names start with its own.
  final bool isLibrary;

  /// Whether the item names a library outside its owner rather than a member of it.
  final bool isReference;
  static final Map<String, LvItemType> _byText = {for (final type in values) type.text: type};
  static LvItemType of(String text) => _byText[text] ?? unknown;
}

/// A `Property`'s `Type` attribute.
enum LvPropertyType {
  binary('Bin'),
  boolean('Bool'),
  integer('Int'),
  path('Path'),
  reference('Ref'),
  string('Str'),
  unsignedInteger('UInt'),
  xml('Xml'),

  /// A type not listed here; the property's [LvProperty.typeName] holds it.
  unknown('');

  const LvPropertyType(this.text);
  final String text;
  static final Map<String, LvPropertyType> _byText = {for (final type in values) type.text: type};
  static LvPropertyType of(String text) => _byText[text] ?? unknown;
}

/// One `Property` of a library file's root or of an item.
class LvProperty {
  LvProperty(this.typeName, this.text) : type = LvPropertyType.of(typeName);
  final LvPropertyType type;
  final String typeName;

  /// The element's text; for an [LvPropertyType.xml] property, its markup.
  final String text;

  /// The bytes of an [LvPropertyType.binary] property; null for any other.
  Uint8List? get bytes => type == LvPropertyType.binary ? lvFlattenedTextBytes(text) : null;
}

/// One `Item` of a library or project file: a member, a folder, a target, a build specification, …
class LvLibraryItem {
  LvLibraryItem(this.name, this.typeName, {this.url, this.parent, this.properties = const {}})
    : type = LvItemType.of(typeName);
  final String name;
  final LvItemType type;
  final String typeName;

  /// The item's `URL` attribute, a path relative to the file taken as a directory or one starting
  /// at a LabVIEW directory such as `/<vilib>/`; null for an item that is only a grouping.
  final String? url;

  /// The index in [LvLibraryFile.items] of the item that encloses this one; null at the top.
  final int? parent;
  final Map<String, LvProperty> properties;
}

/// A LabVIEW library, class, XControl, XNode or project file: an XML `Item` tree with `Property`
/// entries. The qualified name of a member is the owning files' names and then the member's,
/// `Lib.lvlib`, `Class.lvclass`, `Member.vi`; an enclosing item adds nothing to it.
class LvLibraryFile {
  LvLibraryFile._(this.kind, this.fileName, this.items, this.properties);
  final LvLibraryKind kind;

  /// The file's own name, such as `MB Master.lvlib`.
  final String fileName;

  /// Every item, each after the item that encloses it.
  final List<LvLibraryItem> items;

  /// The root's `Property` entries by name, such as `NI.Lib.Version`.
  final Map<String, LvProperty> properties;

  /// A class's private data control, the RSRC control file its
  /// `NI.LVClass.FlattenedPrivateDataCTL` property flattens as a byte array; null for a file that
  /// is not a class or a class without one.
  Uint8List? get privateDataControl {
    if (kind != LvLibraryKind.lvClass) return null;
    final bytes = properties['NI.LVClass.FlattenedPrivateDataCTL']?.bytes;
    return bytes == null ? null : lvFlattenedByteArray(bytes);
  }

  /// Parses [xml] from the file named [fileName].
  factory LvLibraryFile.parse(String xml, {required String fileName}) {
    final kind = LvLibraryKind.ofPath(fileName);
    if (kind == null) throw FormatException('not a LabVIEW library file name: $fileName');
    final root = XmlDocument.parse(xml).rootElement;
    if (root.name.local != kind.rootElement) {
      throw FormatException('a .${kind.extension} file holds a <${kind.rootElement}> root, not <${root.name.local}>');
    }
    String attribute(XmlElement element, String name) =>
        element.getAttribute(name) ??
        (throw FormatException('a <${element.name.local}> without a $name attribute in $fileName'));
    Map<String, LvProperty> propertiesOf(XmlElement element) => {
      for (final child in element.childElements)
        if (child.name.local == 'Property')
          if (attribute(child, 'Type') case final type)
            attribute(child, 'Name'): LvProperty(
              type,
              type == LvPropertyType.xml.text ? child.innerXml : child.innerText,
            ),
    };
    final items = <LvLibraryItem>[];
    void walk(XmlElement element, int? parent) {
      for (final child in element.childElements) {
        if (child.name.local != 'Item') continue;
        final properties = propertiesOf(child);
        items.add(
          LvLibraryItem(
            attribute(child, 'Name'),
            attribute(child, 'Type'),
            url: child.getAttribute('URL'),
            parent: parent,
            properties: properties.isEmpty ? const {} : properties,
          ),
        );
        walk(child, items.length - 1);
      }
    }

    walk(root, null);
    return LvLibraryFile._(kind, fileName, items, propertiesOf(root));
  }
}
