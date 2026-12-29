import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:material_ui/material_ui.dart';

import 'span_annotations.dart';
import 'vi_overview.dart';

class ViTypesView extends StatefulWidget {
  ViTypesView({super.key, required this.document});

  final LwDoc? document;

  @override
  State<ViTypesView> createState() => _ViTypesViewState();
}

class _ViTypesViewState extends State<ViTypesView> {
  static const double _minFont = 9;
  static const double _maxFont = 28;
  double _fontSize = 13;
  void _bumpFont(double delta) =>
      setState(() => _fontSize = (_fontSize + delta).clamp(_minFont, _maxFont));

  late final String? _listing = switch (widget.document) {
    final doc? when doc.types.list.isNotEmpty || doc.dataSpaces.isNotEmpty =>
      typeListing(doc),
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final listing = _listing;
    if (listing == null) {
      return const Center(child: Text('This file holds no data types.'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Smaller text',
              visualDensity: VisualDensity.compact,
              onPressed: _fontSize <= _minFont ? null : () => _bumpFont(-1),
              icon: const Icon(Icons.text_decrease, size: 18),
            ),
            Text('${_fontSize.round()}', style: const TextStyle(fontSize: 12)),
            IconButton(
              tooltip: 'Larger text',
              visualDensity: VisualDensity.compact,
              onPressed: _fontSize >= _maxFont ? null : () => _bumpFont(1),
              icon: const Icon(Icons.text_increase, size: 18),
            ),
          ],
        ),
        Expanded(
          child: Scrollbar(
            child: SingleChildScrollView(
              primary: true,
              padding: const EdgeInsets.all(8),
              child: SelectableText(
                listing,
                style: TextStyle(
                  fontFamily: monospace,
                  fontSize: _fontSize,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

const int _lineCap = 2000;
const int _itemCap = 64;

String typeListing(LwDoc doc) {
  final index = {for (final (i, t) in doc.types.list.indexed) t: i};
  String ref(LwType t) => switch (index[t]) {
    final i? => '#$i',
    null => describeType(t),
  };
  String items(Iterable<String> all) {
    final list = all.take(_itemCap + 1).toList();
    return list.length > _itemCap
        ? '${list.take(_itemCap).join(', ')}, …'
        : list.join(', ');
  }

  final out = StringBuffer();
  var lines = 0;
  void line(String text) {
    if (lines++ < _lineCap) out.writeln(text);
  }

  line('types (${doc.types.list.length})');
  for (final (i, t) in doc.types.list.indexed) {
    final label = t.label.isEmpty ? '' : " '${t.label}'";
    final detail = switch (t) {
      LwType(enumeration: final e?) => ' { ${items(e.items)} }',
      LwType(cluster: final c?) => ' { ${items(c.members.map(ref))} }',
      LwType(array: final a?) => ' of ${ref(a.element)}',
      LwType(typedef: final d?) => ' ${d.name.join(':')} = ${ref(d.base)}',
      LwType(function: final f?) =>
        ' (${items(f.parameters.map((p) => ref(p.type)))})',
      _ => '',
    };
    line('  #$i ${typeCodeName(t.code)}$label$detail');
  }
  if (doc.types.top.isNotEmpty) {
    line('');
    line(
      'top types (${doc.types.top.length}, ${doc.types.heap.length} named by the heaps)',
    );
    final connector = switch (doc.types.connectorPane) {
      final c? => doc.types.top.indexOf(c),
      null => -1,
    };
    for (final (i, t) in doc.types.top.indexed) {
      line('  $i: ${ref(t)}${i == connector ? '  (connector pane)' : ''}');
    }
  }
  for (final space in doc.dataSpaces) {
    line('');
    line('data space ${space.id} (${space.types.length})');
    for (final (i, t) in space.types.indexed) {
      final flags = space.flags[i].bits.toRadixString(16);
      line('  $i: ${ref(t)}  flags 0x$flags');
    }
  }
  if (lines > _lineCap) out.writeln('… (+${lines - _lineCap} more lines)');
  return out.toString();
}

String describeType(LwType t) => switch (t) {
  LwType(array: final a?) => '${describeType(a.element)}[]',
  LwType(typedef: final d?) when d.name.isNotEmpty => d.name.last,
  _ when t.label.isNotEmpty => "${typeCodeName(t.code)} '${t.label}'",
  _ => typeCodeName(t.code),
};
