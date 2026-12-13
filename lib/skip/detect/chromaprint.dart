// Pure Dart port of Chromaprint's default (TEST2) audio fingerprint, which
// tells where two episodes play the same intro or credits music.
import 'dart:math' as math;
import 'dart:typed_data';

const sampleRate = 11025;
const _frameSize = 4096;
const _hop = _frameSize ~/ 3;
const _bands = 12;
const _minFreq = 28;
const _maxFreq = 3520;
const _filterWidth = 16;

/// Seconds between consecutive fingerprint points.
const pointSeconds = _hop / sampleRate;

/// Fingerprints mono 16-bit PCM at [sampleRate].
Uint32List fingerprint(Int16List samples) {
  final rows = _normalize(_smooth(_chroma(samples)));
  return _subFingerprints(rows);
}

List<Float64List> _chroma(Int16List samples) {
  final window = Float64List(_frameSize);
  for (var i = 0; i < _frameSize; i++) {
    window[i] =
        (0.54 - 0.46 * math.cos(2 * math.pi * i / (_frameSize - 1))) / 32767;
  }
  final minIndex = math.max(1, (_frameSize * _minFreq / sampleRate).round());
  final maxIndex = math.min(
    _frameSize ~/ 2,
    (_frameSize * _maxFreq / sampleRate).round(),
  );
  final notes = Int8List(_frameSize ~/ 2);
  for (var i = minIndex; i < maxIndex; i++) {
    final octave =
        math.log(i * sampleRate / _frameSize / (440 / 16)) / math.ln2;
    notes[i] = (_bands * (octave - octave.floorToDouble())).floor();
  }

  final fft = _Fft(_frameSize);
  final rows = <Float64List>[];
  for (var start = 0; start + _frameSize <= samples.length; start += _hop) {
    for (var i = 0; i < _frameSize; i++) {
      fft.re[i] = samples[start + i] * window[i];
      fft.im[i] = 0;
    }
    fft.run();
    final row = Float64List(_bands);
    for (var i = minIndex; i < maxIndex; i++) {
      row[notes[i]] += fft.re[i] * fft.re[i] + fft.im[i] * fft.im[i];
    }
    rows.add(row);
  }
  return rows;
}

List<Float64List> _smooth(List<Float64List> rows) {
  const coefficients = [0.25, 0.75, 1.0, 0.75, 0.25];
  final out = <Float64List>[];
  for (var r = 0; r + coefficients.length <= rows.length; r++) {
    final row = Float64List(_bands);
    for (var k = 0; k < coefficients.length; k++) {
      for (var b = 0; b < _bands; b++) {
        row[b] += coefficients[k] * rows[r + k][b];
      }
    }
    out.add(row);
  }
  return out;
}

List<Float64List> _normalize(List<Float64List> rows) {
  for (final row in rows) {
    var sum = 0.0;
    for (final v in row) {
      sum += v * v;
    }
    final norm = math.sqrt(sum);
    for (var b = 0; b < _bands; b++) {
      row[b] = norm < 0.01 ? 0 : row[b] / norm;
    }
  }
  return rows;
}

Uint32List _subFingerprints(List<Float64List> rows) {
  final image = _IntegralImage(rows);
  final count = math.max(0, rows.length - _filterWidth + 1);
  final out = Uint32List(count);
  for (var x = 0; x < count; x++) {
    var bits = 0;
    for (final c in _classifiers) {
      bits = (bits << 2) | _grayCode[c.quantize(c.apply(image, x))];
    }
    out[x] = bits;
  }
  return out;
}

const _grayCode = [0, 1, 3, 2];

/// Prefix sums so any time × band rectangle sums in constant time.
class _IntegralImage {
  _IntegralImage(List<Float64List> rows)
    : _sums = Float64List((rows.length + 1) * (_bands + 1)) {
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < _bands; c++) {
        _sums[(r + 1) * (_bands + 1) + c + 1] =
            rows[r][c] + _at(r, c + 1) + _at(r + 1, c) - _at(r, c);
      }
    }
  }

  final Float64List _sums;

  double _at(int r, int c) => _sums[r * (_bands + 1) + c];

  /// Sum over rows [r1, r2) and bands [c1, c2).
  double area(int r1, int c1, int r2, int c2) =>
      _at(r2, c2) - _at(r1, c2) - _at(r2, c1) + _at(r1, c1);
}

class _Classifier {
  const _Classifier(
    this.type,
    this.y,
    this.height,
    this.width,
    this.t0,
    this.t1,
    this.t2,
  );

  final int type, y, height, width;
  final double t0, t1, t2;

  int quantize(double v) => v < t1 ? (v < t0 ? 0 : 1) : (v < t2 ? 2 : 3);

  double apply(_IntegralImage image, int x) {
    final w = width, h = height;
    double a, b;
    switch (type) {
      case 0:
        a = image.area(x, y, x + w, y + h);
        b = 0;
      case 1:
        final h2 = h ~/ 2;
        a = image.area(x, y + h2, x + w, y + h);
        b = image.area(x, y, x + w, y + h2);
      case 2:
        final w2 = w ~/ 2;
        a = image.area(x + w2, y, x + w, y + h);
        b = image.area(x, y, x + w2, y + h);
      case 3:
        final w2 = w ~/ 2, h2 = h ~/ 2;
        a =
            image.area(x, y + h2, x + w2, y + h) +
            image.area(x + w2, y, x + w, y + h2);
        b =
            image.area(x, y, x + w2, y + h2) +
            image.area(x + w2, y + h2, x + w, y + h);
      case 4:
        final h3 = h ~/ 3;
        a = image.area(x, y + h3, x + w, y + 2 * h3);
        b =
            image.area(x, y, x + w, y + h3) +
            image.area(x, y + 2 * h3, x + w, y + h);
      default:
        final w3 = w ~/ 3;
        a = image.area(x + w3, y, x + 2 * w3, y + h);
        b =
            image.area(x, y, x + w3, y + h) +
            image.area(x + 2 * w3, y, x + w, y + h);
    }
    return math.log(1 + a) - math.log(1 + b);
  }
}

// Chromaprint's trained TEST2 classifiers: filter type, band, bands, frames.
const _classifiers = [
  _Classifier(0, 4, 3, 15, 1.98215, 2.35817, 2.63523),
  _Classifier(4, 4, 6, 15, -1.03809, -0.651211, -0.282167),
  _Classifier(1, 0, 4, 16, -0.298702, 0.119262, 0.558497),
  _Classifier(3, 8, 2, 12, -0.105439, 0.0153946, 0.135898),
  _Classifier(3, 4, 4, 8, -0.142891, 0.0258736, 0.200632),
  _Classifier(4, 0, 3, 5, -0.826319, -0.590612, -0.368214),
  _Classifier(1, 2, 2, 9, -0.557409, -0.233035, 0.0534525),
  _Classifier(2, 7, 3, 4, -0.0646826, 0.00620476, 0.0784847),
  _Classifier(2, 6, 2, 16, -0.192387, -0.029699, 0.215855),
  _Classifier(2, 1, 3, 2, -0.0397818, -0.00568076, 0.0292026),
  _Classifier(5, 10, 1, 15, -0.53823, -0.369934, -0.190235),
  _Classifier(3, 6, 2, 10, -0.124877, 0.0296483, 0.139239),
  _Classifier(2, 1, 1, 14, -0.101475, 0.0225617, 0.231971),
  _Classifier(3, 5, 6, 4, -0.0799915, -0.00729616, 0.063262),
  _Classifier(1, 9, 2, 12, -0.272556, 0.019424, 0.302559),
  _Classifier(3, 4, 2, 14, -0.164292, -0.0321188, 0.0846339),
];

/// In-place iterative radix-2 FFT.
class _Fft {
  _Fft(this.n)
    : re = Float64List(n),
      im = Float64List(n),
      _cos = Float64List(n ~/ 2),
      _sin = Float64List(n ~/ 2),
      _reversed = Int32List(n) {
    final bits = math.log(n) ~/ math.ln2;
    for (var i = 0; i < n; i++) {
      var r = 0;
      for (var b = 0; b < bits; b++) {
        r |= ((i >> b) & 1) << (bits - 1 - b);
      }
      _reversed[i] = r;
    }
    for (var i = 0; i < n ~/ 2; i++) {
      _cos[i] = math.cos(-2 * math.pi * i / n);
      _sin[i] = math.sin(-2 * math.pi * i / n);
    }
  }

  final int n;
  final Float64List re, im, _cos, _sin;
  final Int32List _reversed;

  void run() {
    for (var i = 0; i < n; i++) {
      final j = _reversed[i];
      if (j > i) {
        final tr = re[i], ti = im[i];
        re[i] = re[j];
        im[i] = im[j];
        re[j] = tr;
        im[j] = ti;
      }
    }
    for (var size = 2; size <= n; size <<= 1) {
      final half = size >> 1, step = n ~/ size;
      for (var start = 0; start < n; start += size) {
        for (var k = 0; k < half; k++) {
          final wr = _cos[k * step], wi = _sin[k * step];
          final a = start + k, b = a + half;
          final xr = re[b] * wr - im[b] * wi;
          final xi = re[b] * wi + im[b] * wr;
          re[b] = re[a] - xr;
          im[b] = im[a] - xi;
          re[a] += xr;
          im[a] += xi;
        }
      }
    }
  }
}
