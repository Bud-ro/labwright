import 'dart:convert';

import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:material_ui/material_ui.dart';

import 'span_annotations.dart';

typedef UndecodedResource = ({String tag, int id, String name, int length});

class ViCoverageView extends StatefulWidget {
  ViCoverageView({super.key, required this.document});

  final LwDoc? document;

  @override
  State<ViCoverageView> createState() => _ViCoverageViewState();
}

class _ViCoverageViewState extends State<ViCoverageView> {
  late final List<UndecodedResource> _resources = [
    for (final r in widget.document?.undecoded ?? const <LwDocResource>[])
      (
        tag: latin1.decode(r.tag),
        id: r.id,
        name: r.name,
        length: r.body.length,
      ),
  ];

  late final int _restFields = restFieldCount(widget.document);

  @override
  Widget build(BuildContext context) {
    if (widget.document == null) {
      return const Center(
        child: Text('No file is open.', style: TextStyle(color: Colors.grey)),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text('Not yet decoded', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          _resources.isEmpty
              ? 'Every resource of this file is decoded.'
              : '${_resources.length} resources the library carries whole:',
        ),
        const SizedBox(height: 6),
        for (final r in _resources)
          Text(
            '${r.tag}  id ${r.id}  ${r.length} B${r.name.isEmpty ? '' : '  ${r.name}'}',
            style: const TextStyle(fontFamily: monospace, fontSize: 12.5),
          ),
        const SizedBox(height: 16),
        Text(
          '$_restFields fields of the panel and diagram objects no member names',
        ),
      ],
    );
  }
}

int restFieldCount(LwDoc? doc) {
  var count = 0;
  final pending = [?doc?.vi?.frontPanel?.root, ?doc?.vi?.blockDiagram?.root];
  while (pending.isNotEmpty) {
    final o = pending.removeLast();
    count += o.rest.length;
    pending.addAll(o.children);
  }
  return count;
}
