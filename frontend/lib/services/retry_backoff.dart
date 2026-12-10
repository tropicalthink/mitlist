import 'dart:math';

/// Exponential backoff with full jitter, for retrying against a server over
/// a link that may be failing.
///
/// Each [next] after a failure in a row waits a uniformly random time
/// between zero and `base * 2^failures`, capped at [cap]. The doubling keeps
/// a dead link from being hammered; the randomness keeps many phones that
/// lost the same server (an outage, a deploy) from all coming back in the
/// same second. [reset] once something gets through.
class RetryBackoff {
  RetryBackoff({required this.base, required this.cap, Random? random})
      : _random = random ?? Random();

  final Duration base;
  final Duration cap;
  final Random _random;
  int _failures = 0;

  /// Failures in a row since the last [reset].
  int get failures => _failures;

  /// How long to wait before the next try, counting one more failure.
  Duration next() {
    final ceiling = base * pow(2, min(_failures, 20));
    if (_failures < 20) _failures++;
    return (ceiling > cap ? cap : ceiling) * _random.nextDouble();
  }

  void reset() => _failures = 0;
}
