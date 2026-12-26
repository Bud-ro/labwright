import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:material_ui/material_ui.dart';

import 'rsrc_facts.dart';
import 'span_annotations.dart';
import 'vctp_view.dart';

class ViTypesView extends StatefulWidget {
  ViTypesView({super.key, required this.document});

  final LwDocument? document;

  @override
  State<ViTypesView> createState() => _ViTypesViewState();
}

class _ViTypesViewState extends State<ViTypesView> {
  bool _showBytes = false;
  static const int _typeCap = 500;
  static const int _itemCap = 64;

  static const double _minFont = 9;
  static const double _maxFont = 28;
  double _fontSize = 13;
  void _bumpFont(double delta) =>
      setState(() => _fontSize = (_fontSize + delta).clamp(_minFont, _maxFont));

  static List<int> _namedTypes(LwDocument doc) {
    if (doc.typePools.length == 0) return const [];
    final first = doc.typePools.typesFirst(0);
    return [
      for (var t = first; t < first + doc.typePools.typesCount(0); t++)
        if (doc.typeLabel(t).isNotEmpty) t,
    ];
  }

  static int _typeCount(LwDocument doc) =>
      doc.typePools.length == 0 ? 0 : doc.typePools.typesCount(0);

  String _render(LwDocument doc) {
    final named = _namedTypes(doc);
    final out = StringBuffer()
      ..writeln(
        '// Recovered data types — VCTP type pool (${_typeCount(doc)} types, ${named.length} named).',
      )
      ..writeln(
        '// Kinds and structure as the library reads them; not executable Dart.',
      )
      ..writeln();
    for (final type in named.take(_typeCap)) {
      final label = doc.typeLabel(type);
      final shape = doc.types.shape(type);
      if (shape == LwTypeShape.enum$) {
        final items = doc.typeTexts(type);
        final more = items.length > _itemCap ? ', …' : '';
        out.writeln('enum $label { ${items.take(_itemCap).join(', ')}$more }');
      } else if (shape == LwTypeShape.cluster &&
          doc.types.wordsCount(type) > 0) {
        final first = doc.typeViews.membersFirst(type);
        final members = [
          for (var m = first; m < first + doc.typeViews.membersCount(type); m++)
            doc.typeMembers.type(m),
        ];
        final fields = members
            .take(_itemCap)
            .map((member) {
              final memberLabel = member == lwNone ? '' : doc.typeLabel(member);
              final kind = shapeName(doc, member);
              return memberLabel.isNotEmpty
                  ? '  $kind $memberLabel;'
                  : '  $kind;';
            })
            .join('\n');
        final more = members.length > _itemCap
            ? '\n  // (+${members.length - _itemCap} more)'
            : '';
        out.writeln('$label {\n$fields$more\n}');
      } else {
        out.writeln('${shapeName(doc, type)} $label');
      }
    }
    if (named.length > _typeCap)
      out.writeln(
        '// (+${named.length - _typeCap} more named types not shown)',
      );
    return out.toString();
  }

  static String shapeName(LwDocument doc, int type) => type == lwNone
      ? '?'
      : doc.types.shape(type) == LwTypeShape.array
      ? doc.typeName(type)
      : typeCodeName(doc.types.code(type));

  @override
  Widget build(BuildContext context) {
    final doc = widget.document;
    if (doc == null || _typeCount(doc) == 0) {
      return const Center(
        child: Text('No data types recovered (VCTP) for this file.'),
      );
    }
    final canCorrelate = doc.extentOf(LwTable.typePools, 0) != lwNone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              if (!_showBytes) ...[
                IconButton(
                  tooltip: 'Smaller text',
                  visualDensity: VisualDensity.compact,
                  onPressed: _fontSize <= _minFont ? null : () => _bumpFont(-1),
                  icon: const Icon(Icons.text_decrease, size: 18),
                ),
                Text(
                  '${_fontSize.round()}',
                  style: const TextStyle(fontSize: 12),
                ),
                IconButton(
                  tooltip: 'Larger text',
                  visualDensity: VisualDensity.compact,
                  onPressed: _fontSize >= _maxFont ? null : () => _bumpFont(1),
                  icon: const Icon(Icons.text_increase, size: 18),
                ),
              ],
              const Spacer(),
              if (canCorrelate)
                SegmentedButton<bool>(
                  style: SegmentedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: const [
                    ButtonSegment(value: false, label: Text('Listing')),
                    ButtonSegment(value: true, label: Text('Bytes ↔ types')),
                  ],
                  selected: {_showBytes},
                  onSelectionChanged: (s) =>
                      setState(() => _showBytes = s.first),
                ),
            ],
          ),
        ),
        Expanded(
          child: _showBytes && canCorrelate
              ? VctpCorrelationView(document: doc)
              : Scrollbar(
                  child: SingleChildScrollView(
                    primary: true,
                    padding: const EdgeInsets.all(8),
                    child: SelectableText(
                      _render(doc),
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
