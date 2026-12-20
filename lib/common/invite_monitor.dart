import 'dart:async';

/// Coalesce lifecycle, account, room and network events. Only one check can
/// run at a time, including the time spent waiting for an invitation dialog.
class InviteMonitor {
  InviteMonitor(this.check);
  final Future<bool> Function() check;
  Timer? _timer;
  bool _active = false, _busy = false, _pending = false;
  int _failures = 0;

  void update(bool enabled) {
    _active = enabled;
    _timer?.cancel();
    _pending = enabled;
    if (enabled && !_busy) {
      _timer = Timer(const Duration(milliseconds: 300), _run);
    }
  }

  Future<void> _run() async {
    if (!_active || _busy) return;
    _busy = true;
    _pending = false;
    try {
      _failures = await check() ? 0 : _failures + 1;
    } finally {
      _busy = false;
      if (_active) {
        if (_pending) {
          update(true);
        } else {
          const intervals = [20, 40, 80, 120];
          _timer = Timer(
            Duration(seconds: intervals[_failures.clamp(0, 3)]),
            _run,
          );
        }
      }
    }
  }
}
