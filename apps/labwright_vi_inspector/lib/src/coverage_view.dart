import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:material_ui/material_ui.dart';

class ViCoverageView extends StatelessWidget {
  ViCoverageView({super.key, required this.document});

  final LwDocument? document;

  static const Color _decodedColor = Color(0xFF4C8C4C);
  static const Color _undecodedColor = Color(0xFF8A8A8A);
  static const Color _faultColor = Color(0xFFB0703F);
  static const Color _deviationColor = Color(0xFF3F6FB0);

  @override
  Widget build(BuildContext context) {
    final doc = document;
    if (doc == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Byte coverage is unavailable: no RSRC file is open.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey),
          ),
        ),
      );
    }
    final tags = tagCoverage(doc);
    final total = tags.fold(0, (sum, t) => sum + t.bytes);
    final undecoded = tags.fold(0, (sum, t) => sum + t.undecoded);
    final decoded = total - undecoded;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(
          'Decoded coverage',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        const Text(
          'How much of each section body the library reads into typed fields, '
          'and how much it carries as undecoded bytes.',
          style: TextStyle(color: Colors.grey, fontSize: 12),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _headline(
                context,
                label: 'Content decoded',
                value: _pct(decoded, total),
                caption: '${_fmt(decoded)} of ${_fmt(total)} section bytes',
                color: _decodedColor,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _headline(
                context,
                label: 'Faults',
                value: '${doc.faults.length}',
                caption: 'places decoding stopped',
                color: _faultColor,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _headline(
                context,
                label: 'Deviations',
                value: '${doc.deviations.length}',
                caption: 'places the file breaks a writer rule',
                color: _deviationColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _BarSection(
          title: 'Content level (compressed sections at inflated size)',
          total: total,
          segments: [
            _Seg('decoded', decoded, _decodedColor),
            _Seg('undecoded', undecoded, _undecodedColor),
          ],
        ),
        const SizedBox(height: 16),
        const Text('By tag', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        for (final t in tags)
          _catRow(
            '${t.tag}${t.sections > 1 ? ' ×${t.sections}' : ''}'
            '${t.opaque > 0 ? ' (${t.opaque} opaque)' : ''}',
            t.bytes - t.undecoded,
            t.bytes,
          ),
      ],
    );
  }

  Widget _headline(
    BuildContext context, {
    required String label,
    required String value,
    required String caption,
    required Color color,
  }) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withValues(alpha: 0.5)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        const SizedBox(height: 2),
        Text(caption, style: const TextStyle(fontSize: 11, color: Colors.grey)),
      ],
    ),
  );

  static Widget _catRow(String label, int bytes, int total) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        SizedBox(
          width: 200,
          child: Text(label, style: const TextStyle(color: Colors.grey)),
        ),
        SizedBox(
          width: 80,
          child: Text(_fmt(bytes), style: const TextStyle(fontSize: 13)),
        ),
        Text(
          _pct(bytes, total),
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
      ],
    ),
  );

  static String _pct(int part, int total) =>
      total == 0 ? '—' : '${(100 * part / total).toStringAsFixed(1)}%';

  static String _fmt(int byteCount) => byteCount >= 1024
      ? '${(byteCount / 1024).toStringAsFixed(1)} KB'
      : '$byteCount B';
}

class _Seg {
  const _Seg(this.label, this.bytes, this.color);
  final String label;
  final int bytes;
  final Color color;
}

class _BarSection extends StatelessWidget {
  const _BarSection({
    required this.title,
    required this.total,
    required this.segments,
  });
  final String title;
  final int total;
  final List<_Seg> segments;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 18,
            child: Row(
              children: [
                for (final seg in segments)
                  if (seg.bytes > 0)
                    Expanded(
                      flex: seg.bytes,
                      child: Container(color: seg.color),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            for (final seg in segments)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: seg.color,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Text(
                    '${seg.label}  ${ViCoverageView._fmt(seg.bytes)} · ${ViCoverageView._pct(seg.bytes, total)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

typedef TagCoverage = ({
  String tag,
  int sections,
  int opaque,
  int bytes,
  int undecoded,
});

List<TagCoverage> tagCoverage(LwDocument doc) {
  final byTag = <int, TagCoverage>{};
  final sections = doc.sections;
  final coverage = doc.coverages;
  for (var c = 0; c < coverage.length; c++) {
    final s = coverage.section(c);
    final table = sections.bodyTable(s);
    if (table == LwTable.files) continue;
    final tag = sections.tag(s);
    final before =
        byTag[tag] ??
        (
          tag: lwFourccText(tag),
          sections: 0,
          opaque: 0,
          bytes: 0,
          undecoded: 0,
        );
    byTag[tag] = (
      tag: before.tag,
      sections: before.sections + 1,
      opaque: before.opaque + (table == LwTable.opaques ? 1 : 0),
      bytes: before.bytes + coverage.inflatedLen(c),
      undecoded: before.undecoded + coverage.undecoded(c),
    );
  }
  return byTag.values.toList()..sort((a, b) => b.bytes.compareTo(a.bytes));
}
