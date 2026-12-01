import 'dart:typed_data';

import '../doc/vi_doc.dart';
import '../generated/block_views.dart';
import '../viparse.dart';

/// Every distinct library name in the VI's `LIBN` sections, in section order.
List<String> readOwningLibraryNames(Uint8List viBytes) => owningLibraryNamesOf(sectionsOrEmpty(viBytes));

List<String> owningLibraryNamesOf(Iterable<ViSection> sections) {
  final out = <String>[];
  for (final section in sections) {
    if (section.tag != 'LIBN') continue;
    final names = ViLibraryNames.ofSection(section);
    for (var i = 0; i < names.length; i++) {
      if (!out.contains(names[i])) out.add(names[i]);
    }
  }
  return out;
}
