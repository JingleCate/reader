/// One device has a stable random installation ID and a durable counter.
/// Each book has its own clock. Persist all its heads in one transaction.
enum BookFormat { txt, epub, pdf }

final class Progress {
  final String bookId;
  final String device;
  final BookFormat format;
  final String anchor;
  final Map<String, int> clock;

  Progress(
    this.bookId,
    this.device,
    this.format,
    this.anchor,
    Map<String, int> version,
  ) : clock = Map.unmodifiable(version) {
    if (bookId.isEmpty ||
        device.isEmpty ||
        anchor.isEmpty ||
        !clock.containsKey(device) ||
        clock.entries.any((e) => e.key.isEmpty || e.value <= 0)) {
      throw const FormatException('Invalid progress');
    }
  }

  factory Progress.fromJson(Map<String, dynamic> json) {
    if (json['v'] != 1) throw const FormatException('Unknown schema');
    return Progress(
      json['book'] as String,
      json['device'] as String,
      BookFormat.values.byName(json['format'] as String),
      json['anchor'] as String,
      Map<String, int>.from(json['clock'] as Map),
    );
  }

  Map<String, Object> toJson() => {
    'v': 1,
    'book': bookId,
    'device': device,
    'format': format.name,
    'anchor': anchor,
    'clock': clock,
  };

  bool includes(Progress other) =>
      bookId == other.bookId &&
      format == other.format &&
      other.clock.entries.every((e) => (clock[e.key] ?? 0) >= e.value);
}

final class ReadingHistory {
  final String bookId;
  final BookFormat format;
  final List<Progress> _heads = [];
  void reset() => _heads.clear();
  ReadingHistory(this.bookId, this.format);

  List<Progress> get heads => List.unmodifiable(_heads);

  bool receive(Progress incoming) {
    if (incoming.bookId != bookId || incoming.format != format) {
      throw const FormatException('Different book or edition');
    }
    for (final p in _heads) {
      if (!p.includes(incoming)) continue;
      if (incoming.includes(p) &&
          (incoming.anchor != p.anchor || incoming.device != p.device)) {
        throw const FormatException('Counter reused');
      }
      return false;
    }
    _heads.removeWhere(incoming.includes);
    _heads.add(incoming);
    return true;
  }

  /// Only call after actual reading or explicit selection, never on preview.
  Progress save(String device, String anchor, {bool resolveConflict = false}) {
    if (_heads.length > 1 && !resolveConflict) {
      throw StateError('Choose a reading position first');
    }
    final next = <String, int>{};
    for (final p in _heads) {
      for (final e in p.clock.entries) {
        if (e.value > (next[e.key] ?? 0)) next[e.key] = e.value;
      }
    }
    next[device] = (next[device] ?? 0) + 1;
    final progress = Progress(bookId, device, format, anchor, next);
    receive(progress);
    return progress;
  }
}
