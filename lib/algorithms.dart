// ════════════════════════════════════════════════════════════════
//  R4 Deflector 구간 자동 검출/제거 + Runout 계산
//  데스크톱 DMD.py 의 detect_deflector_regions()/compute_runout_stats()를
//  그대로 포팅했다. (numpy가 없는 환경의 이동평균 2회 근사 경로와 동일)
// ════════════════════════════════════════════════════════════════
import 'dart:math';

double _mean(List<double> xs) => xs.isEmpty ? 0 : xs.reduce((a, b) => a + b) / xs.length;

double _median(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = [...xs]..sort();
  final n = s.length;
  return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2.0;
}

double _pstdev(List<double> xs) {
  if (xs.length < 2) return 0;
  final m = _mean(xs);
  final varr = xs.map((v) => (v - m) * (v - m)).reduce((a, b) => a + b) / xs.length;
  return sqrt(varr);
}

List<double> movingAverage(List<double> y, int window) {
  final n = y.length;
  if (n == 0 || window <= 1) return [...y];
  final half = window ~/ 2;
  final out = <double>[];
  for (int i = 0; i < n; i++) {
    final lo = max(0, i - half);
    final hi = min(n, i + half + 1);
    final seg = y.sublist(lo, hi);
    out.add(_mean(seg));
  }
  return out;
}

/// numpy 미사용 근사: 이동평균 2회 적용 (데스크톱 폴백 경로와 동일)
List<double> savgolSmooth(List<double> y, {int window = 11}) {
  final n = y.length;
  int w = window;
  if (w > n) w = (n % 2 == 1) ? n : max(3, n - 1);
  if (w < 5 || n < w) return movingAverage(y, min(3, n) == 0 ? 1 : min(3, n));
  return movingAverage(movingAverage(y, w), w);
}

List<double> firstDerivative(List<double> y) {
  final n = y.length;
  if (n < 2) return List.filled(n, 0.0);
  final d = <double>[y[1] - y[0]];
  for (int i = 1; i < n - 1; i++) {
    d.add((y[i + 1] - y[i - 1]) / 2.0);
  }
  d.add(y[n - 1] - y[n - 2]);
  return d;
}

class MadScale {
  final double med;
  final double scale;
  MadScale(this.med, this.scale);
}

MadScale madScale(List<double> values) {
  final med = _median(values);
  final mad = _median(values.map((v) => (v - med).abs()).toList());
  final scale = mad > 1e-9 ? 1.4826 * mad : 1e-9;
  return MadScale(med, scale);
}

class DeflectorRegion {
  final int start;
  final int end; // exclusive
  final int valleyIdx;
  DeflectorRegion(this.start, this.end, this.valleyIdx);
}

class DetectResult {
  final List<DeflectorRegion> regions;
  final Set<int> badIdx;
  final List<double> filtered;
  DetectResult(this.regions, this.badIdx, this.filtered);
}

DetectResult detectDeflectorRegions(
  List<double> samples, {
  int smoothWindow = 5,
  int sgWindow = 11,
  double derivK = 4.0,
  double recoveryK = 2.0,
  int maxLen = 400,
}) {
  final n = samples.length;
  if (n < 6) {
    return DetectResult([], {}, [...samples]);
  }
  final sw = min(smoothWindow, n % 2 == 1 ? n : n - 1);
  final gw = min(sgWindow, n % 2 == 1 ? n : n - 1);

  final smoothed = movingAverage(samples, sw);
  final filtered = savgolSmooth(smoothed, window: gw);
  final dy = firstDerivative(filtered);

  final ms = madScale(dy);
  final thresh = derivK * ms.scale;

  final regions = <DeflectorRegion>[];
  int i = 0;
  while (i < n) {
    if ((ms.med - dy[i]) > thresh) {
      final start = i;
      final preStart = max(0, start - 15);
      List<double> preWindow = filtered.sublist(preStart, start);
      if (preWindow.isEmpty) preWindow = [filtered[max(0, start - 1)]];
      final baseline = _mean(preWindow);
      final localStd = preWindow.length > 1 ? _pstdev(preWindow) : 0.0;
      final tol = [
        recoveryK * localStd,
        recoveryK * ms.scale,
        baseline.abs() * 0.01,
        1e-6,
      ].reduce(max);

      int j = start;
      int steps = 0;
      int recoveredRun = 0;
      const needRun = 3;
      while (j < n && steps < maxLen) {
        if ((filtered[j] - baseline).abs() <= tol) {
          recoveredRun++;
          if (recoveredRun >= needRun) break;
        } else {
          recoveredRun = 0;
        }
        j++;
        steps++;
      }
      final end = j;
      if (end > start) {
        int valleyIdx = start;
        double minVal = filtered[start];
        for (int k = start; k < end; k++) {
          if (filtered[k] < minVal) {
            minVal = filtered[k];
            valleyIdx = k;
          }
        }
        regions.add(DeflectorRegion(start, end, valleyIdx));
      }
      i = end > i ? end : i + 1;
    } else {
      i++;
    }
  }

  final badIdx = <int>{};
  for (final r in regions) {
    for (int k = r.start; k < r.end; k++) {
      badIdx.add(k);
    }
  }
  return DetectResult(regions, badIdx, filtered);
}

class RunoutStats {
  final List<double> valid;
  final double max, min, mean, runout, peak, valley, rms, roundness;
  RunoutStats({
    required this.valid,
    required this.max,
    required this.min,
    required this.mean,
    required this.runout,
    required this.peak,
    required this.valley,
    required this.rms,
    required this.roundness,
  });
}

RunoutStats? computeRunoutStats(List<double> samples, Set<int> badIdx) {
  final valid = <double>[];
  for (int i = 0; i < samples.length; i++) {
    if (!badIdx.contains(i)) valid.add(samples[i]);
  }
  if (valid.length < 2) return null;
  final vmax = valid.reduce(max);
  final vmin = valid.reduce(min);
  final mean = _mean(valid);
  final runout = vmax - vmin;
  final rms = sqrt(valid.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) / valid.length);
  return RunoutStats(
    valid: valid,
    max: vmax,
    min: vmin,
    mean: mean,
    runout: runout,
    peak: vmax - mean,
    valley: mean - vmin,
    rms: rms,
    roundness: runout / 2.0,
  );
}

double? calcRange(List<double> samples) {
  if (samples.isEmpty) return null;
  return samples.reduce(max) - samples.reduce(min);
}

class R4Result {
  final double? runout;
  final RunoutStats? stats;
  final List<int> removedIdx;
  final List<DeflectorRegion> regions;
  R4Result(this.runout, this.stats, this.removedIdx, this.regions);
}

R4Result calcR4(List<double> samples, double derivK, double recoveryK) {
  final det = detectDeflectorRegions(samples, derivK: derivK, recoveryK: recoveryK);
  final stats = computeRunoutStats(samples, det.badIdx);
  final removed = det.badIdx.toList()..sort();
  return R4Result(stats?.runout, stats, removed, det.regions);
}
