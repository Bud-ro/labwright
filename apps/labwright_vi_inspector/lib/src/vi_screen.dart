import 'dart:io';
import 'dart:isolate';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'bd_oracle.dart';
import 'bd_text_font.dart';
import 'corpus_browser.dart';
import 'coverage_view.dart';
import 'demo_vi.dart';
import 'diagram_scene.dart';
import 'diagram_view.dart';
import 'front_panel_view.dart';
import 'hex_view.dart';
import 'images_view.dart';
import 'representative_vis.dart';
import 'span_annotations.dart';
import 'subvi_icon_resolver.dart';
import 'types_view.dart';
import 'vi_demo.dart';
import 'vi_icon.dart';
import 'vi_images.dart';
import 'vi_overview.dart';

class ViInspectorScreen extends StatefulWidget {
  ViInspectorScreen({
    super.key,
    this.initialBytes,
    this.initialSource,
    this.fetchBytes = fetchViBytes,
    this.loadCorpus = _loadCorpusLibrary,
  });

  final Future<Uint8List> Function(Uri) fetchBytes;

  final Future<CorpusLibrary> Function() loadCorpus;

  final Uint8List? initialBytes;

  final String? initialSource;

  @override
  State<ViInspectorScreen> createState() => _ViInspectorScreenState();
}

Future<CorpusLibrary> _loadCorpusLibrary() async => CorpusLibrary.open();

Future<({Uint8List? bytes, String? error})> _readOffUi(String path) =>
    Isolate.run(() {
      if (!File(path).existsSync()) {
        return (bytes: null, error: 'No such file: $path');
      }
      try {
        return (bytes: File(path).readAsBytesSync(), error: null);
      } on FileSystemException catch (e) {
        return (bytes: null, error: 'Could not read $path: ${e.message}');
      }
    });

Future<(Map<String, ViIcon>, Map<String, BdClassPens>)> _projectOffUi(
  String viPath,
  Set<String> wanted,
  Set<String> classes,
  int levelsUp,
) => Isolate.run(
  () => (
    resolveSubViIcons(viPath, wanted, levelsUp: levelsUp),
    resolveClassPens(viPath, classes, levelsUp: levelsUp),
  ),
);

class _ViInspectorScreenState extends State<ViInspectorScreen> {
  LwDocument? _doc;
  Uint8List? _bytes;
  DiagramScene? _scene;
  ViOverview? _overview;
  ViImages _images = const ViImages();
  bool _snippet = false;
  Map<String, ViIcon> _subViIcons = const {};
  Map<String, BdClassPens> _classPens = const {};
  String? _error;
  String _source = '';
  bool _dragging = false;

  int _loadSerial = 0;

  String? _fetchingRep;

  Directory? _repProjectDir;

  Future<CorpusLibrary>? _corpus;

  int _opening = 0;

  void _setDoc(LwDocument? next) {
    final previous = _doc;
    _doc = next;
    if (previous == null || identical(previous, next)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => previous.release());
  }

  void _show(
    LwDocument doc,
    Uint8List bytes,
    String source,
    LwDocSource of,
    Map<String, ViIcon> subViIcons, {
    DiagramScene? scene,
    Map<String, BdClassPens> classPens = const {},
  }) {
    _setDoc(doc);
    final shown = scene ?? DiagramScene.of(doc);
    _bytes = bytes;
    _scene = shown;
    _overview = ViOverview.of(doc.doc, shown);
    _images = ViImages.of(doc.doc);
    _snippet = of == LwDocSource.snippet;
    _subViIcons = subViIcons;
    _classPens = classPens;
    _error = null;
    _source = _snippet ? 'snippet: $source' : source;
    _loadSerial++;
  }

  void _fail(String error, String source) {
    _setDoc(null);
    _bytes = null;
    _scene = null;
    _overview = null;
    _error = error;
    _source = source;
  }

  @override
  void initState() {
    super.initState();
    _source = widget.initialSource ?? '';
    if (widget.initialBytes case final bytes?) {
      final of = sourceOfName(_source);
      final load = openVi(bytes, of);
      if (load.document case final doc?) {
        _show(doc, bytes, _source, of, const {});
      } else {
        _error = load.error;
      }
    }
  }

  Future<void> _load(
    String source, {
    required LwDocSource of,
    Uint8List? bytes,
    String? viPath,
    int levelsUp = kSubViLevelsUp,
  }) async {
    final ticket = ++_opening;
    final read = bytes != null
        ? (bytes: bytes, error: null)
        : await _readOffUi(viPath!);
    if (!mounted || ticket != _opening) return;
    final data = read.bytes;
    if (data == null) {
      setState(() => _fail(read.error!, source));
      return;
    }
    final load = await openViInBackground(data, of);
    final doc = load.document;
    if (!mounted || ticket != _opening) {
      doc?.release();
      return;
    }
    if (doc == null) {
      setState(() => _fail(load.error!, source));
      return;
    }
    final scene = DiagramScene.of(doc);
    await loadSystemFamilies({for (final o in scene.objects) ?o.labelFontName});
    final wanted = subViWantedNamesOf(scene);
    final classes = classPensWantedOf(scene);
    final (icons, pens) = viPath == null || wanted.isEmpty && classes.isEmpty
        ? (const <String, ViIcon>{}, const <String, BdClassPens>{})
        : await _projectOffUi(viPath, wanted, classes, levelsUp);
    if (!mounted || ticket != _opening) {
      doc.release();
      return;
    }
    setState(
      () => _show(doc, data, source, of, icons, scene: scene, classPens: pens),
    );
  }

  void _loadPath(String path) {
    if (path.isEmpty) return;
    _load(path, of: sourceOfName(path), viPath: path);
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
      final levelsUp = vi.path.split('/').length - 1;
      await _load(
        'GitHub: ${vi.repo} · ${vi.name}${deps}',
        of: sourceOfName(fetched.mainPath),
        bytes: fetched.bytes,
        viPath: fetched.mainPath,
        levelsUp: levelsUp,
      );
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _fail('Could not fetch ${vi.name}: $e', vi.rawUrl.toString()),
      );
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
            sourceOfName(hit.hit.path),
          );
        }
      },
      onOpenFeatured: _openRepresentative,
    );
  }

  Future<void> _openRemote(Uri url, String label, LwDocSource of) async {
    if (_fetchingRep != null) return;
    setState(() => _fetchingRep = label);
    try {
      final bytes = await widget.fetchBytes(url);
      if (!mounted) return;
      await _load('GitHub: $label', of: of, bytes: bytes);
    } catch (e) {
      if (!mounted) return;
      setState(() => _fail('Could not fetch $label: $e', url.toString()));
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
  void dispose() {
    _setDoc(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icon = _images.bestIcon;
    final overview = _overview;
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
                if (overview != null && overview.name.isNotEmpty)
                  Text(
                    overview.name,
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
                  onPressed: () => _load(
                    'demo VI (synthetic)',
                    of: LwDocSource.rsrc,
                    bytes: kDemoVi,
                  ),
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
                      : overview == null
                      ? _Empty(dragging: _dragging)
                      : DefaultTabController(
                          length: _snippet ? 8 : 7,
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
                                  const Tab(text: 'Hex'),
                                  if (_snippet) const Tab(text: 'Oracle'),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Expanded(
                                child: TabBarView(
                                  children: [
                                    _SummaryView(
                                      overview: overview,
                                      onOpenEmbedded: (file) => _load(
                                        'embedded: ${file.name}',
                                        of: LwDocSource.rsrc,
                                        bytes: _doc!.emit(
                                          LwDocForm.stored,
                                          of: file.doc,
                                        ),
                                      ),
                                    ),
                                    FrontPanelView(
                                      key: ValueKey('fp:$_loadSerial'),
                                      document: _doc,
                                    ),
                                    ViDiagramView(
                                      key: ValueKey('bd:$_loadSerial'),
                                      table: _scene,
                                      emptyHint:
                                          'No block-diagram objects in this file.',
                                      subViNames: overview.subViNames,
                                      viImages: _images,
                                      subViIcons: _subViIcons,
                                      classPens: _classPens,
                                    ),
                                    ViTypesView(
                                      key: ValueKey('types:$_loadSerial'),
                                      document: _doc?.doc,
                                    ),
                                    ViImagesView(
                                      key: ValueKey('img:$_loadSerial'),
                                      images: _images,
                                    ),
                                    ViCoverageView(
                                      key: ValueKey('cov:$_loadSerial'),
                                      document: _doc?.doc,
                                    ),
                                    HexView(
                                      key: ValueKey('hex:$_loadSerial'),
                                      bytes: _bytes!,
                                    ),
                                    if (_snippet)
                                      BdOracleView(
                                        key: ValueKey('oracle:$_loadSerial'),
                                        table: _scene,
                                        referenceBytes: _bytes,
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

class _SummaryView extends StatelessWidget {
  const _SummaryView({required this.overview, required this.onOpenEmbedded});
  final ViOverview overview;
  final void Function(EmbeddedFile) onOpenEmbedded;

  static const int _subViCap = 40;
  static const int _embeddedCap = 60;

  static const Map<LwDocKind, String> _kindLabels = {
    LwDocKind.vi: 'VI',
    LwDocKind.control: 'Control / typedef',
    LwDocKind.llb: 'Library',
    LwDocKind.menu: 'Menu',
  };

  @override
  Widget build(BuildContext context) {
    final embedded = overview.embedded;
    return ListView(
      children: [
        _Section('Identity', [
          _kv('Kind', _kindLabels[overview.kind]!),
          if (overview.version case final version?)
            _kv('LabVIEW version', version),
          if (overview.title case final title?) _kv('Title', title),
        ]),
        const SizedBox(height: 16),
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
          for (final file in embedded.take(_embeddedCap))
            InkWell(
              onTap: () => onOpenEmbedded(file),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.open_in_new,
                      size: 14,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      file.name.isEmpty ? '(unnamed)' : file.name,
                      style: const TextStyle(
                        fontSize: 12,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ],
                ),
              ),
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
            _cap('Links', overview.hasLinks),
          ],
        ),
      ],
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
