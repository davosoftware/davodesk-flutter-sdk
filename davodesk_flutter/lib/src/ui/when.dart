import 'package:material_ui/material_ui.dart';

import '../domain/models.dart';

// Times on messages and list rows (app feedback, third round, spec §2), as the web
// widget writes them: in the phone's time zone, with the SDK's English day words.

/// More than this between two of one speaker's messages starts a new run.
const _runGap = Duration(minutes: 5);

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

bool _dayBefore(DateTime at, DateTime now) =>
    _sameDay(at, DateTime(now.year, now.month, now.day - 1));

/// "17 Nov", with the year when it isn't [now]'s.
String _shortDate(DateTime at, DateTime now) {
  final date = '${at.day} ${_months[at.month - 1]}';
  return at.year == now.year ? date : '$date ${at.year}';
}

/// The line above a day's first message, by the phone's date: "Today", "Yesterday",
/// "Mon 17 Nov", or "Mon 17 Nov 2025" in another year.
String dayLabel(DateTime at, DateTime now) {
  final local = at.toLocal();
  final today = now.toLocal();
  if (_sameDay(local, today)) return 'Today';
  if (_dayBefore(local, today)) return 'Yesterday';
  return '${_weekdays[local.weekday - 1]} ${_shortDate(local, today)}';
}

/// A message's time, in 12 or 24 hours as the phone is set.
String timeLabel(BuildContext context, DateTime at) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(at.toLocal()),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

/// A list row's time: today's [timeLabel], "Yesterday", "17 Nov", or "17 Nov 2025".
String rowWhen(BuildContext context, DateTime at, DateTime now) {
  final local = at.toLocal();
  final today = now.toLocal();
  if (_sameDay(local, today)) return timeLabel(context, at);
  if (_dayBefore(local, today)) return 'Yesterday';
  return _shortDate(local, today);
}

/// Which messages open a day, and so carry its line. A message with no time opens none,
/// and a day opens once, though the times go back.
List<bool> dayStarts(List<ChatMessage> messages) {
  final opened = <DateTime>{};
  return [
    for (final message in messages)
      switch (message.sentAt?.toLocal()) {
        final at? => opened.add(DateTime(at.year, at.month, at.day)),
        null => false,
      },
  ];
}

String _speaker(ChatMessage message) =>
    '${message.senderType.name}:${message.senderDisplayName ?? ''}';

/// Which messages end a run, and so carry its time: the next one is someone else's, more
/// than five minutes later, or on another day. The last one always does. A message with
/// no time ends a run only by its speaker.
List<bool> runEnds(List<ChatMessage> messages) => [
  for (final (index, message) in messages.indexed)
    if (index == messages.length - 1)
      true
    else
      _endsBefore(message, messages[index + 1]),
];

bool _endsBefore(ChatMessage message, ChatMessage next) {
  if (_speaker(next) != _speaker(message)) return true;
  final at = message.sentAt?.toLocal();
  final then = next.sentAt?.toLocal();
  if (at == null || then == null) return false;
  return then.difference(at) > _runGap || !_sameDay(at, then);
}
