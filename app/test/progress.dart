import 'dart:convert';

import '../lib/reader_sync.dart';

void check(bool ok) {
  if (!ok) throw StateError('Progress invariant failed');
}

void main() {
  final phone = ReadingHistory('edition', BookFormat.txt);
  final pc = ReadingHistory('edition', BookFormat.txt);
  final mac = ReadingHistory('edition', BookFormat.txt);
  final start = phone.save('android', 'byte:5100');
  check(pc.receive(Progress.fromJson(jsonDecode(jsonEncode(start.toJson())))));
  final a = phone.save('android', 'byte:8000');
  final b = pc.save('windows', 'byte:2200');
  for (final history in [phone, pc, mac]) {
    history.receive(b);
    history.receive(a);
    check(!history.receive(start));
    check(history.heads.length == 2);
  }
  var refused = false;
  try {
    mac.save('mac', 'byte:8100');
  } on StateError {
    refused = true;
  }
  check(refused);
  final picked = mac.save('mac', b.anchor, resolveConflict: true);
  for (final history in [phone, pc]) {
    check(history.receive(picked));
    check(!history.receive(a) && !history.receive(picked));
    check(history.heads.single.anchor == 'byte:2200');
  }
  print('Progress conflict, reread, duplicate and stale replay OK');
}
