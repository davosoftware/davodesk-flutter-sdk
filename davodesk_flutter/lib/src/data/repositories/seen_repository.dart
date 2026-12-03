import 'dart:convert';

import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models.dart';

final _log = Logger('DavoDesk');

/// The key prefix the SDK kept what the customer saw under, before the API kept it.
const _legacyPrefix = 'davodesk.seen.';
final _ticketId = RegExp(r'^[a-f\d]{24}$', caseSensitive: false);

/// Whether [t] shows as unread (app feedback, third round, spec §4): the API counts it,
/// unless the customer saw it in this run as far as its news, so a re-read that left before
/// the mark landed cannot bring the dot back. The news is compared, not `updatedAt`: a
/// write stamps that a moment after the message it adds.
bool shownUnread(TicketSummary t, Map<String, DateTime> seenUpTo) {
  if (!t.unread) return false;
  final mark = seenUpTo[t.id];
  if (mark == null) return true;
  final news = _newsAt(t);
  return news == null || news.isAfter(mark);
}

/// When [t]'s news came: its last message, or a rating asked; `updatedAt` stands in when
/// neither is there.
DateTime? _newsAt(TicketSummary t) {
  final times = [t.lastMessage?.sentAt, t.satisfaction?.requestedAt].nonNulls;
  if (times.isEmpty) return t.updatedAt;
  return times.reduce((a, b) => a.isAfter(b) ? a : b);
}

/// What the SDK stored on the device before the API kept it, one key per customer: each
/// customer's read once, handed over to the API, then forgotten (app feedback, third
/// round, spec §4).
class LegacyMarkers {
  SharedPreferencesAsync? _preferences;

  /// The markers kept for `subject` on `channelId` (`unknown` without one): ticket id to
  /// the time the customer saw it, ticket ids only.
  Future<Map<String, DateTime>> read(String channelId, String? subject) async {
    final stored = await _guard(
      () async => _store()?.getString(_keyOf(channelId, subject)),
    );
    final decoded = stored == null ? null : _decode(stored);
    if (decoded is! Map<String, Object?>) return const {};
    return {
      for (final MapEntry(:key, :value) in decoded.entries)
        if (_ticketId.hasMatch(key) && value is String)
          key: ?DateTime.tryParse(value),
    };
  }

  /// Removes the markers kept for `subject` on `channelId`; another customer's on this
  /// phone wait for that customer.
  Future<void> forget(String channelId, String? subject) async {
    await _guard(() async {
      await _store()?.remove(_keyOf(channelId, subject));
      return null;
    });
  }

  static String _keyOf(String channelId, String? subject) =>
      '$_legacyPrefix$channelId.${subject == null || subject.isEmpty ? 'unknown' : subject}';

  SharedPreferencesAsync? _store() => _preferences ??= SharedPreferencesAsync();

  static Future<T?> _guard<T>(Future<T?> Function() use) async {
    try {
      return await use();
    } on Object catch (error) {
      _log.fine('The old unread markers could not be read: $error');
      return null;
    }
  }

  static Object? _decode(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }
}
