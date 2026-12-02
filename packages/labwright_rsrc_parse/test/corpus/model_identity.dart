import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import '../../tool/model_json.dart';
import '../corpus_dirs.dart';

const ViModelBuilder _builder = ViModelBuilder.cellHeaps;

Map<String, int> _census(CorpusVi vi) {
  final model = vi.model;
  final today = model == null ? modelJsonOrError(vi.bytes, ViModelBuilder.tables) : modelJson(model);
  return {if (!sameModelJson(modelJsonOrError(vi.bytes, _builder), today)) _builder.name: 1};
}

const modelIdentityLaw = CorpusLaw('model_identity', _census);

void modelIdentityTests() {
  test('every model built from the cell document equals the model built from today\'s tables', () async {
    expect(await modelIdentityLaw.nonzero([_builder.name]), isEmpty);
  });
}
