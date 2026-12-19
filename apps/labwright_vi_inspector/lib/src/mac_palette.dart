const int _opaque = 0xFF000000;
const int _white = 0xFFFFFFFF;
const int _black = 0xFF000000;
const int _redShift = 16;
const int _greenShift = 8;
const int _paletteSize = 256;
const int _cubeSize = 215;
const int _cubeSide = 6;
const int _cubePlane = _cubeSide * _cubeSide;
const int _greyFirst = 245;
const int _redFirst = 215;
const int _greenFirst = 225;
const int _blueFirst = 235;
const List<int> _cubeSteps = [255, 204, 153, 102, 51, 0];
const List<int> _ramp = [238, 221, 187, 170, 136, 119, 85, 68, 34, 17];

enum IconDepth {
  mono(1),
  fourBit(4),
  eightBit(8);

  const IconDepth(this.bits);
  final int bits;

  static IconDepth? ofBits(int bits) {
    for (final depth in values) {
      if (depth.bits == bits) return depth;
    }
    return null;
  }
}

const List<int> _mac16 = <int>[
  0xFFFFFFFF,
  0xFFFCF305,
  0xFFFF6402,
  0xFFDD0806,
  0xFFF20884,
  0xFF4600A5,
  0xFF0000D4,
  0xFF02ABEA, //
  0xFF1FB714,
  0xFF006411,
  0xFF562C05,
  0xFF90713A,
  0xFFC0C0C0,
  0xFF808080,
  0xFF404040,
  0xFF000000,
];

final List<int> _mac256 = () {
  final table = List<int>.filled(_paletteSize, _black);
  for (var x = 0; x < _cubeSize; x++) {
    final r = _cubeSteps[x ~/ _cubePlane];
    final g = _cubeSteps[(x ~/ _cubeSide) % _cubeSide];
    final b = _cubeSteps[x % _cubeSide];
    table[x] = _opaque | r << _redShift | g << _greenShift | b;
  }
  for (var i = 0; i < _ramp.length; i++) {
    final v = _ramp[i];
    table[_redFirst + i] = _opaque | v << _redShift;
    table[_greenFirst + i] = _opaque | v << _greenShift;
    table[_blueFirst + i] = _opaque | v;
    table[_greyFirst + i] = _opaque | v << _redShift | v << _greenShift | v;
  }
  return table;
}();

int macIconArgb(IconDepth depth, int index) => switch (depth) {
  IconDepth.mono => index != 0 ? _black : _white,
  IconDepth.fourBit => _mac16[index % _mac16.length],
  IconDepth.eightBit => _mac256[index % _paletteSize],
};
