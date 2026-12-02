import '../corpus_dirs.dart';

import 'cell_edit.dart';
import 'corpus_snapshot.dart';
import 'heap_edit.dart';
import 'invariants.dart';
import 'ir_json.dart';
import 'model_identity.dart';
import 'model_serialize.dart';
import 'pane_terminal_census.dart';
import 'wire_branch_oracle.dart';
import 'wire_one_anchored_oracle.dart';
import 'wire_render_style_census.dart';
import 'wire_route_census.dart';

/// Every corpus law, as the worker applies them to each VI.
const List<CorpusLaw<Object?>> corpusLaws = [
  cellEditLaw,
  corpusSnapshotLaw,
  heapEditLaw,
  invariantsLaw,
  irJsonLaw,
  modelIdentityLaw,
  modelSerializeLaw,
  paneTerminalCensusLaw,
  wireBranchOracleLaw,
  wireOneAnchoredOracleLaw,
  wireRenderStyleCensusLaw,
  wireRouteCensusLaw,
];
