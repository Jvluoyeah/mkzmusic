import 'package:audio_service/audio_service.dart';

/// One buffer per FM session. Replacing the queue invalidates pending pages.
class FmBuffer {
  FmBuffer({
    required this.fetch,
    required this.queue,
    required this.index,
    required this.append,
    required this.active,
  });
  final Future<List<MediaItem>> Function() fetch;
  final List<MediaItem> Function() queue;
  final int Function() index;
  final Future<void> Function(List<MediaItem>) append;
  final bool Function() active;
  Future<void>? _pending;
  bool _cancelled = false;
  void cancel() => _cancelled = true;
  bool get _live => !_cancelled && active() && queue().isNotEmpty;

  Future<void> refill() {
    if (!_live || queue().length - index() > 5) return Future.value();
    return _pending ??= _fill().whenComplete(() => _pending = null);
  }

  Future<void> _fill() async {
    for (
      var page = 0;
      page < 4 && _live && queue().length - index() < 10;
      page++
    ) {
      final batch = await fetch();
      if (!_live || batch.isEmpty) return;
      final ids = queue().map((e) => e.id).toSet();
      final fresh = batch
          .where((e) => e.id.isNotEmpty && ids.add(e.id))
          .toList();
      if (fresh.isEmpty) {
        if (page > 0) return;
        continue;
      }
      await append(fresh);
    }
  }
}
