import 'dart:typed_data';

import '../doc/vi_doc.dart';
import '../generated/block_views.dart';
import '../viparse.dart';

/// Every distinct library name in the VI's `LIBN` sections, in section order.
List<String> readOwningLibraryNames(Uint8List viBytes) => owningLibraryNamesOf(embeddedSectionsOrEmpty(viBytes));

List<String> owningLibraryNamesOf(Iterable<ViSection> embeddedSections) {
  final out = <String>[];
  for (final section in embeddedSections) {
    if (section.tag != 'LIBN') continue;
    final names = ViLibraryNames.ofSection(section);
    for (var i = 0; i < names.length; i++) {
      if (!out.contains(names[i])) out.add(names[i]);
    }
  }
  return out;
}
