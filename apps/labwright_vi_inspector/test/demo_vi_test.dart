import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_vi_inspector/src/demo_vi.dart';

import 'rsrc_fixture.dart';

void main() {
  test(
    'the bundled demo VI is the fixture image',
    () => expect(kDemoVi, demoViImage()),
  );
}
