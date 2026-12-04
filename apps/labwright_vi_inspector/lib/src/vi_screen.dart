import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart'
    show
        DecodedSection,
        ViImages,
        ViLegacyIcon,
        ViModel,
        buildViModelFromDecoded,
        decodeSections,
        readSubViNames,
        subViWantedNames,
        viImagesOf;

import 'bd_oracle.dart';
import 'corpus_browser.dart';
import 'coverage_view.dart';
import 'demo_vi.dart';
import 'diagram_view.dart';
import 'front_panel_view.dart';
import 'hex_view.dart';
import 'images_view.dart';
import 'representative_vis.dart';
import 'rsrc_facts.dart';
import 'span_annotations.dart';
import 'subvi_icon_resolver.dart';
import 'types_view.dart';
import 'vi_demo.dart';
import 'vi_overview.dart';

class ViInspectorScreen extends StatefulWidget {
  ViInspectorScreen({
    super.key,
    this.initialDocument,
    this.initialSource,
    this.fetchBytes = fetchViBytes,
    this.loadCorpus = _loadCorpusLibrary,
  });

  final Future<Uint8List> Function(Uri) fetchBytes;

  /// Loads the fetched corpus for the Examples browser; null when none is fetched.
  final Future<CorpusLibrary> Function() loadCorpus;

  final RsrcDocument? initialDocument;

  final String? initialSource;

  @override
  State<ViInspectorScreen> createState() => _ViInspectorScreenState();
}

Future<CorpusLibrary> _loadCorpusLibrary() async => CorpusLibrary.open();

class _Legacy {
  const _Legacy({
    this.model,
    this.sections = const [],
    this.images = const ViImages(),
  });

  factory _Legacy.of(Uint8List bytes) {
    ViModel? model;
    var sections = const <DecodedSection>[];
    var images = const ViImages();
    try {
      sections = decodeSections(bytes);
      model = buildViModelFromDecoded(
        sections,
        subViNames: readSubViNames(bytes),
      );
    } catch (_) {
      sections = const [];
      model = null;
    }
    try {
      images = viImagesOf(sections);
    } catch (_) {
      images = const ViImages();
    }
    return _Legacy(model: model, sections: sections, images: images);
  }

  final ViModel? model;
  final List<DecodedSection> sections;
  final ViImages images;
}

class _ViInspectorScreenState extends State<ViInspectorScreen> {
  RsrcDocument? _doc;
  ViOverview? _overview;
  String? _error;
  String _source = '';
  bool _dragging = false;
  _Legacy _legacy = const _Legacy();
  ViModel? get _model => _legacy.model;
  List<DecodedSection> get _sections => _legacy.sections;

  /// Counts loads; every tab body is keyed by it so a new file gets fresh tab state.
  int _loadSerial = 0;
  ViImages get _images => _legacy.images;

  Uint8List? _snippetPng;

  String? _fetchingRep;

  Directory? _repProjectDir;

  Future<CorpusLibrary>? _corpus;

  Map<String, ViLegacyIcon> _subViIcons = const {};

  @override
  void initState() {
    super.initState();
    _source = widget.initialSource ?? '';
    if (widget.initialDocument case final doc?) {
      _doc = doc;
      _overview = ViOverview.of(doc);
      _legacy = _Legacy.of(doc.emit());
    }
  }

  void _loadBytes(
    Uint8List bytes,
    String source, {
    Map<String, ViLegacyIcon> Function(Set<String> wanted)? subViIcons,
  }) {
    final load = openVi(bytes);
    final doc = load.document;
    if (doc == null) {
      setState(() {
        _doc = null;
        _overview = null;
        _error = load.error;
        _source = source;
        _snippetPng = null;
      });
      return;
    }
    final snippet = doc.files.wrapper(0) == LwWrapper.png.value;
    final legacy = _Legacy.of(snippet ? doc.emit() : bytes);
    setState(() {
      _doc = doc;
      _overview = ViOverview.of(doc);
      _error = null;
      _source = snippet ? 'snippet: $source' : source;
      _legacy = legacy;
      _loadSerial++;
      _snippetPng = snippet ? bytes : null;
      _subViIcons = switch ((subViIcons, legacy.model?.primaryBlockDiagram)) {
        (final resolve?, final diagram?) => resolve(subViWantedNames(diagram)),
        _ => const {},
      };
    });
  }

  void _loadPath(String path) {
    if (path.isEmpty) return;
    final file = File(path);
    if (!file.existsSync()) {
      setState(() {
        _doc = null;
        _error = 'No such file: $path';
        _source = path;
      });
      return;
    }
    final Uint8List bytes;
    try {
      bytes = file.readAsBytesSync();
    } on FileSystemException catch (e) {
      setState(() {
        _doc = null;
        _error = 'Could not read $path: ${e.message}';
        _source = path;
      });
      return;
    }
    _loadBytes(
      bytes,
      path,
      subViIcons: (wanted) => resolveSubViIcons(path, wanted),
    );
  }

  Future<void> _openRepresentative(RepresentativeVi vi) async {
    if (_fetchingRep != null) return;
    setState(() => _fetchingRep = vi.name);
    final previous = _repProjectDir;
    try {
      final fetched = await fetchRepresentativeVi(vi, fetch: widget.fetchBytes);
      if (!mounted) return;
      _repProjectDir = fetched.projectDir;
      final deps = vi.dependencies.isEmpty
          ? ''
          : ' (+${fetched.fetchedDeps} subVIs'
                '${fetched.failedDeps > 0 ? ', ${fetched.failedDeps} failed' : ''})';
      final mainPath = fetched.mainPath;
      final levelsUp = vi.path.split('/').length - 1;
      _loadBytes(
        fetched.bytes,
        'GitHub: ${vi.repo} · ${vi.name}${deps}',
        subViIcons: (wanted) =>
            resolveSubViIcons(mainPath, wanted, levelsUp: levelsUp),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _doc = null;
        _error = 'Could not fetch ${vi.name}: $e';
        _source = vi.rawUrl.toString();
      });
    } finally {
      if (mounted) setState(() => _fetchingRep = null);
      try {
        previous?.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  void _openCorpusBrowser() {
    _corpus ??= widget.loadCorpus();
    showCorpusBrowser(
      context,
      library: _corpus!,
      fetching: _fetchingRep,
      fetchBytes: widget.fetchBytes,
      onOpen: (library, hit) {
        final local = library.localFileOf(hit);
        if (local != null) {
          _loadPath(local.path);
        } else {
          _openRemote(
            library.remoteUrlOf(hit),
            '${hit.repository} · ${hit.hit.path}',
          );
        }
      },
      onOpenFeatured: _openRepresentative,
    );
  }

  /// Loads a corpus file that is not checked out from its repository on GitHub.
  Future<void> _openRemote(Uri url, String label) async {
    if (_fetchingRep != null) return;
    setState(() => _fetchingRep = label);
    try {
      final bytes = await widget.fetchBytes(url);
      if (!mounted) return;
      _loadBytes(bytes, 'GitHub: $label');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _doc = null;
        _error = 'Could not fetch $label: $e';
        _source = url.toString();
      });
    } finally {
      if (mounted) setState(() => _fetchingRep = null);
    }
  }

  Future<void> _browse() async {
    final result = await FilePicker.pickFiles(
      dialogTitle: 'Open a LabVIEW VI (or a VI-snippet PNG)',
      type: FileType.custom,
      allowedExtensions: const ['vi', 'ctl', 'llb', 'png'],
    );
    if (!mounted) return;
    final files = result?.files ?? const [];
    if (files.isNotEmpty && files.first.path != null)
      _loadPath(files.first.path!);
  }

  @override
  Widget build(BuildContext context) {
    final icon = _images.bestIcon;
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 28,
                  height: 28,
                  child: icon != null
                      ? CustomPaint(painter: LegacyIconPainter(icon))
                      : DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(color: const Color(0xFF666666)),
                            color: const Color(0x14000000),
                          ),
                          child: const Icon(
                            Icons.memory_outlined,
                            size: 16,
                            color: Color(0xFF888888),
                          ),
                        ),
                ),
                if (_overview?.name != null)
                  Text(
                    _overview!.name!,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                if (_source.isNotEmpty)
                  IconButton(
                    key: const Key('copy-path'),
                    tooltip: 'Copy path\n$_source',
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _source));
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(
                          content: Text('Path copied'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_outlined, size: 18),
                  ),
                FilledButton.icon(
                  key: const Key('browse'),
                  onPressed: _browse,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Browse…'),
                ),
                OutlinedButton.icon(
                  key: const Key('demo'),
                  onPressed: () => _loadBytes(kDemoVi, 'demo VI (synthetic)'),
                  icon: const Icon(Icons.science_outlined),
                  label: const Text('Load demo VI'),
                ),
                OutlinedButton.icon(
                  key: const Key('examples'),
                  onPressed: _fetchingRep == null ? _openCorpusBrowser : null,
                  icon: _fetchingRep != null
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome_outlined),
                  label: const Text('Examples'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: DropTarget(
                onDragEntered: (_) => setState(() => _dragging = true),
                onDragExited: (_) => setState(() => _dragging = false),
                onDragDone: (detail) {
                  setState(() => _dragging = false);
                  if (detail.files.isNotEmpty)
                    _loadPath(detail.files.first.path);
                },
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: _dragging
                          ? Theme.of(context).colorScheme.primary
                          : const Color(0x22FFFFFF),
                      width: _dragging ? 2 : 1,
                      style: _dragging ? BorderStyle.solid : BorderStyle.none,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.all(8),
                  child: _error != null
                      ? _ErrorCard(_error!)
                      : _overview == null
                      ? _Empty(dragging: _dragging)
                      : DefaultTabController(
                          length: _snippetPng == null ? 6 : 7,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TabBar(
                                isScrollable: true,
                                tabs: [
                                  const Tab(text: 'Inspect'),
                                  const Tab(text: 'Front Panel'),
                                  const Tab(text: 'Block Diagram'),
                                  const Tab(text: 'Types'),
                                  const Tab(text: 'Images'),
                                  const Tab(text: 'Coverage'),
                                  if (_snippetPng != null)
                                    const Tab(text: 'Oracle'),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Expanded(
                                child: TabBarView(
                                  children: [
                                    _SummaryView(
                                      overview: _overview!,
                                      source: _source,
                                      sections: _sections,
                                      onOpenEmbedded: (vi) {
                                        final bytes = vi.bytes;
                                        if (bytes == null) return;
                                        _loadBytes(
                                          bytes(),
                                          'embedded: ${vi.name ?? 'sub-VI'}',
                                        );
                                      },
                                    ),
                                    FrontPanelView(
                                      key: ValueKey('fp:$_loadSerial'),
                                      panels: _model?.frontPanels,
                                    ),
                                    Column(
                                      children: [
                                        if (_doc case final doc?) ...[
                                          _RecoverySummary(doc, _overview!),
                                          const Divider(height: 1),
                                        ],
                                        Expanded(
                                          child: ViDiagramView(
                                            key: ValueKey('bd:$_loadSerial'),
                                            diagrams: _model?.blockDiagrams,
                                            emptyHint:
                                                'No block-diagram objects recovered in this file.',
                                            subViNames:
                                                _model?.subViNames ?? const [],
                                            viImages: _images,
                                            subViIcons: _subViIcons,
                                            sections: _sections,
                                          ),
                                        ),
                                      ],
                                    ),
                                    ViTypesView(
                                      key: ValueKey('types:$_loadSerial'),
                                      document: _doc,
                                    ),
                                    ViImagesView(
                                      key: ValueKey('img:$_loadSerial'),
                                      images: _images,
                                    ),
                                    ViCoverageView(
                                      key: ValueKey('cov:$_loadSerial'),
                                      document: _doc,
                                    ),
                                    if (_snippetPng != null)
                                      BdOracleView(
                                        key: ValueKey('oracle:$_loadSerial'),
                                        diagram: _model == null
                                            ? null
                                            : bestBlockDiagram(_model!),
                                        referenceBytes: _snippetPng,
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.dragging});
  final bool dragging;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          dragging ? Icons.file_download : Icons.upload_file,
          size: 48,
          color: dragging ? Theme.of(context).colorScheme.primary : Colors.grey,
        ),
        const SizedBox(height: 12),
        Text(
          dragging
              ? 'Drop the .vi to inspect it'
              : 'Drag a .vi or a VI-snippet .png here, or use '
                    'Browse… / Load demo VI / Examples',
          style: const TextStyle(color: Colors.grey),
        ),
      ],
    ),
  );
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: Card(
      color: Colors.red.shade900,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(message, style: const TextStyle(color: Colors.white)),
      ),
    ),
  );
}

class _SummaryView extends StatefulWidget {
  const _SummaryView({
    required this.overview,
    required this.source,
    required this.sections,
    this.onOpenEmbedded,
  });
  final ViOverview overview;
  final String source;
  final List<DecodedSection> sections;

  final void Function(EmbeddedFile)? onOpenEmbedded;

  @override
  State<_SummaryView> createState() => _SummaryViewState();
}

enum _FileKind {
  vi('LVIN', 'VI'),
  control('LVCC', 'Control / typedef'),
  library('LVAR', 'Library'),
  menu('LMNU', 'Menu');

  const _FileKind(this.fourcc, this.label);
  final String fourcc;
  final String label;

  static String labelOf(String fourcc) {
    for (final kind in values) {
      if (kind.fourcc == fourcc) return kind.label;
    }
    return fourcc;
  }
}

class _SummaryViewState extends State<_SummaryView> {
  static const int _subViCap = 40;
  static const int _embeddedCap = 60;

  @override
  Widget build(BuildContext context) {
    final overview = widget.overview;
    final embedded = overview.embedded;
    return ListView(
      children: [
        Text(
          '${_FileKind.labelOf(overview.kind)} · ${overview.tags.length} resource blocks',
          style: const TextStyle(color: Colors.grey),
        ),
        const SizedBox(height: 16),

        _Section('Identity', [
          _kv('Kind', _FileKind.labelOf(overview.kind)),
          _kv('File type', overview.kind),
          _kv('Creator', overview.creator),
          _kv('Format version', '${overview.format}'),
          _kv('Resource blocks', '${overview.tags.length}'),
        ]),
        const SizedBox(height: 16),

        if (overview.versionText != null ||
            overview.savingVersion != null ||
            overview.title != null) ...[
          _Section('Decoded', [
            if (overview.versionText != null)
              _kv('LabVIEW version', overview.versionText!),
            if (overview.savingVersion != null)
              _kv('Saved by', overview.savingVersion!),
            if (overview.title != null) _kv('Title', overview.title!),
          ]),
          const SizedBox(height: 16),
        ],

        if (overview.subViNames.isNotEmpty) ...[
          Text(
            'SubVIs called (${overview.subViNames.length})',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            overview.subViNames.take(_subViCap).join(', ') +
                (overview.subViNames.length > _subViCap
                    ? ', … (+${overview.subViNames.length - _subViCap} more)'
                    : ''),
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 16),
        ],

        if (overview.typeCount > 0) ...[
          Text(
            'Data types (${overview.typeCount}${overview.namedTypeCount > 0 ? ', ${overview.namedTypeCount} named' : ''})',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            overview.typeHistogram.entries
                .map((e) => '${e.key}:${e.value}')
                .join('  '),
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 16),
        ],

        if (overview.libraryNames.isNotEmpty) ...[
          const Text(
            'Owning library',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            overview.libraryNames.join(', '),
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 16),
        ],

        if (embedded.isNotEmpty) ...[
          Text(
            'Embedded VIs (${embedded.length})',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          const Text(
            'Tap to open a nested VI.',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
          const SizedBox(height: 4),
          for (final vi in embedded.take(_embeddedCap))
            Builder(
              builder: (context) {
                final label = vi.name ?? '(name not recovered)';
                final openable =
                    vi.bytes != null && widget.onOpenEmbedded != null;
                return InkWell(
                  onTap: openable ? () => widget.onOpenEmbedded!(vi) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          openable
                              ? Icons.open_in_new
                              : Icons.insert_drive_file,
                          size: 14,
                          color: openable
                              ? Theme.of(context).colorScheme.primary
                              : Colors.grey,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 12,
                              color: vi.name != null ? null : Colors.grey,
                              decoration: openable
                                  ? TextDecoration.underline
                                  : null,
                            ),
                          ),
                        ),
                        Text(
                          _fmtSize(vi.sizeBytes),
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          if (embedded.length > _embeddedCap)
            Text(
              '… (+${embedded.length - _embeddedCap} more)',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          const SizedBox(height: 16),
        ],

        const Text(
          'Capabilities',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _cap('Front panel', overview.hasFrontPanel),
            _cap('Block diagram (logic)', overview.hasBlockDiagram),
            _cap('Connector pane', overview.hasConnectorPane),
            _cap('Sub-VI links', overview.hasLinks),
          ],
        ),
        const SizedBox(height: 16),

        const Text(
          'Resource-block inventory',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          widget.sections.isEmpty
              ? 'No section bytes recovered for this file.'
              : 'Click a highlighted block to inspect its bytes + parsed records (hex view).',
          style: const TextStyle(color: Colors.grey, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final block in overview.tags)
              if (_hasSection(block))
                Tooltip(
                  message: _tagTitle(block),
                  child: ActionChip(
                    label: Text(block),
                    avatar: const Icon(Icons.data_object, size: 16),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _openHex(context, block),
                  ),
                )
              else
                Tooltip(
                  message:
                      '${_tagTitle(block)}\n(bytes not yet extracted for this block)',
                  child: Opacity(
                    opacity: 0.4,
                    child: Chip(
                      label: Text(block),
                      avatar: const Icon(Icons.block, size: 14),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
          ],
        ),

        if (overview.components.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            'Components (by decompressed size)',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          for (final component in overview.components.take(_componentCap))
            _kv(
              component.sectionCount > 1
                  ? '${component.tag} ×${component.sectionCount}'
                  : component.tag,
              component.compressed
                  ? '${_fmtSize(component.inflatedBytes)}  (zlib)'
                  : _fmtSize(component.inflatedBytes),
            ),

          const SizedBox(height: 16),
          const Text(
            'Block inventory',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          const Text(
            'Every resource block, identified via the clean-room catalog (name · size).',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
          const SizedBox(height: 8),
          ..._blockInventory(),
        ],
      ],
    );
  }

  bool _hasSection(String tag) => widget.sections.any((s) => s.tag == tag);

  static const int _componentCap = 20;

  static String _tagTitle(String tag) =>
      tagDoc(fourccOf(tag)) ?? 'resource block';

  List<Widget> _blockInventory() {
    final order = {for (final (i, tag) in widget.overview.tags.indexed) tag: i};
    final items = [...widget.overview.components]
      ..sort((a, b) => order[a.tag]!.compareTo(order[b.tag]!));
    return [
      for (final item in items)
        _kv(
          '${item.sectionCount > 1 ? '${item.tag} ×${item.sectionCount}' : item.tag}  '
          '${tagDoc(fourccOf(item.tag)) ?? 'Unknown (${item.tag})'}',
          _fmtSize(item.inflatedBytes),
        ),
    ];
  }

  void _openHex(BuildContext context, String tag) {
    final matches = [
      for (final section in widget.sections)
        if (section.tag == tag) section,
    ]..sort((a, b) => b.length.compareTo(a.length));
    if (matches.isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: SizedBox(
          width: 1120,
          height: 740,
          child: _HexDialog(
            tag: tag,
            sections: matches,
            allSections: widget.sections,
          ),
        ),
      ),
    );
  }

  static Widget _kv(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 140,
          child: Text(label, style: const TextStyle(color: Colors.grey)),
        ),
        Expanded(child: Text(value)),
      ],
    ),
  );

  static String _fmtSize(int byteCount) => byteCount >= 1024
      ? '${(byteCount / 1024).toStringAsFixed(1)} KB'
      : '$byteCount B';

  static Widget _cap(String label, bool on) => Chip(
    avatar: Icon(
      on ? Icons.check_circle : Icons.remove_circle_outline,
      color: on ? Colors.green : Colors.grey,
      size: 18,
    ),
    label: Text(label),
    backgroundColor: on ? Colors.green.withValues(alpha: 0.12) : null,
  );
}

class _HexDialog extends StatefulWidget {
  const _HexDialog({
    required this.tag,
    required this.sections,
    this.allSections = const [],
  });
  final String tag;
  final List<DecodedSection> sections;

  final List<DecodedSection> allSections;

  @override
  State<_HexDialog> createState() => _HexDialogState();
}

class _HexDialogState extends State<_HexDialog> {
  int _idx = 0;

  @override
  Widget build(BuildContext context) {
    final section = widget.sections[_idx];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Row(
            children: [
              Icon(
                Icons.data_object,
                size: 18,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                '${widget.tag} — byte inspector',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(width: 16),
              if (widget.sections.length > 1)
                DropdownButton<int>(
                  value: _idx,
                  isDense: true,
                  onChanged: (value) => setState(() => _idx = value ?? 0),
                  items: [
                    for (var i = 0; i < widget.sections.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(
                          'section ${widget.sections[i].index} (${widget.sections[i].length} B)',
                        ),
                      ),
                  ],
                ),
              const Spacer(),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: BlockHexView(
              key: ValueKey('${section.tag}:${section.index}'),
              section: section,
              siblings: widget.allSections,
            ),
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.rows);
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      ...rows,
    ],
  );
}

class _RecoverySummary extends StatelessWidget {
  _RecoverySummary(this.doc, this.overview);
  final RsrcDocument doc;
  final ViOverview overview;

  @override
  Widget build(BuildContext context) {
    final objects = doc.objects;
    var diagramObjects = 0, classified = 0, subViCalls = 0;
    for (var o = 0; o < objects.length; o++) {
      if (objects.heap(o) != LwHeapKind.diagram.value) continue;
      diagramObjects++;
      if (objects.role(o) != LwClassRole.unknown.value) classified++;
    }
    for (var n = 0; n < doc.nodes.length; n++) {
      if (doc.nodes.kind(n) == LwNodeKind.subVi.value) subViCalls++;
    }
    final parts = <String>[
      '$diagramObjects BD objects',
      '$classified classified / ${diagramObjects - classified} unknown',
      '${doc.structures.length} structures',
      '${doc.nodes.length} nodes',
      '$subViCalls subVI calls',
      '${overview.typeCount} types',
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recovered: ${parts.join('  ·  ')}',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          const Text(
            'Dataflow wires are drawn from decoded signal endpoints; the wire '
            'datatype and packed route geometry are not decoded.',
            style: TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
