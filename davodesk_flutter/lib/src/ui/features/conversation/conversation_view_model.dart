import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

import '../../../client.dart';
import '../../../data/services/api_service.dart';
import '../../../domain/chat_events.dart' show ResetEvent, TypingBy;
import '../../../domain/conversation.dart' show reduce;
import '../../../domain/models.dart';
import '../../core/scope.dart';
import '../../when.dart';
import '../../words.dart';

final _log = Logger('DavoDesk');

/// The types the API takes as attachments.
const attachmentTypes = {
  'image/jpeg',
  'image/png',
  'image/gif',
  'image/webp',
  'image/heic',
  'application/pdf',
};

/// The largest attachment the API takes: 10 MB.
const maxAttachmentBytes = 10 * 1024 * 1024;

/// A line in the conversation.
sealed class ChatItem {
  /// Creates an item.
  const ChatItem();
}

/// A message: the customer's ([mine]), a person's under their [label], or the bot's. The
/// first of a run of the bot's ([head]) shows the brand's tile ([logoUrl], else the
/// initial of [brand]), the bot's name as its [label], and ✦ when the AI wrote it ([ai]).
/// With the articles it came from and its files. [time] is the server's, under a run's
/// last message only (app feedback, third round, spec §2).
final class const BubbleItem({
  required final String id,
  required final String text,
  final bool mine = false,
  final String? label,
  final bool head = false,
  final bool ai = false,
  final String? brand,
  final String? logoUrl,
  final List<String> sources = const [],
  final List<Attachment> files = const [],
  final BubbleStatus status = BubbleStatus.sent,
  final String? clientId,
  final DateTime? time,
}) extends ChatItem {
  /// Creates a [BubbleItem].
  this;
}

/// Where the customer's own message is (app feedback spec §1); [clientId] names one on
/// its way, for Retry.
enum BubbleStatus {
  /// It came back from the server.
  sent,

  /// On its way: "Sending…".
  sending,

  /// The server refused it: "Not sent", with Retry.
  failed,
}

/// "{name} joined".
final class const JoinedItem(final String name) extends ChatItem {
  /// Creates a [JoinedItem].
  this;
}

/// The line above a day's first message: "Today", "Yesterday", or its date (app
/// feedback, third round, spec §2).
final class const DayItem(final String label) extends ChatItem {
  /// Creates a [DayItem].
  this;
}

/// Someone writing an answer (app feedback spec §2): DavoDesk AI ([ai]), drawn under its
/// run head, the brand's tile ([logoUrl], else the initial of [brand]); or a person on the
/// team. [name] is who it is.
final class const TypingItem({
  required final bool ai,
  required final String name,
  final String? brand,
  final String? logoUrl,
}) extends ChatItem {
  /// Creates a [TypingItem].
  this;
}

/// What the conversation shows.
class const ConversationState({
  required final String title,
  required final String subtitle,
  required final String brandName,
  final String? logoUrl,
  final String? tagline,
  final String? notice,
  final List<ChatItem> items = const [],
  final List<ChatOption> choices = const [],
  final bool confirming = false,
  final bool offerTeam = false,
  final bool reconnecting = false,
  final bool limited = false,
  final String? endedLine,
  final bool closed = false,
  final bool notOffered = false,
  final bool showComposer = true,
  final bool canAttach = false,
  final String placeholder = 'Ask a question…',
  final String? attachError,
  final bool failed = false,
}) {
  /// Creates a [ConversationState].
  this;
}

/// The conversation's state: the live chat as the screens draw it, and what the
/// customer can do in it.
class ConversationViewModel extends ChangeNotifier {
  /// Creates the view model over [_client] for the channel [_config]; [_pick] picks
  /// attachments, and [_fresh] starts a new conversation first.
  ConversationViewModel(
    this._client,
    this._config,
    this._pick, {
    this._fresh = false,
  }) {
    _client.conversation.addListener(_changed);
  }

  final DavoDeskClient _client;
  final ChannelConfig _config;
  final Future<UploadFile?> Function(AttachFrom from) _pick;
  bool _fresh;
  bool _failed = false;
  String? _attachError;

  /// What the conversation shows now.
  ConversationState get state {
    // A new chat draws as one from the page's first frame; it starts just after.
    final chat = _fresh
        ? reduce(_client.conversation.value, const ResetEvent())
        : _client.conversation.value;
    final brand = _config.brandName;
    final ai = _config.aiAgentName;
    final person = chat.humanJoined
        ? switch (chat.agentName?.trim()) {
            final String name when name.isNotEmpty => name,
            _ => teamName(brand),
          }
        : null;
    final reference = switch (chat.ticketId) {
      final id? => ' · ${referenceOf(id)}',
      null => '',
    };
    final ended = chat.ended;
    final closed = ended == 'ticket_closed';
    // The brand switched to answering from its articles only while the chat was open
    // (app feedback, third round, spec §1).
    final notOffered = ended == 'assistant_only';
    final last = chat.messages.lastOrNull;
    final confirming =
        ended == null &&
        last != null &&
        last.senderType == SenderType.bot &&
        last.confirmationRequested;
    final firstStaff = chat.messages.indexWhere(
      (message) => message.senderType == SenderType.staff,
    );
    final joinedAt = person == null
        ? -1
        : (firstStaff >= 0 ? firstStaff : chat.messages.length);
    final heads = botHeads(chat.messages);
    final starts = dayStarts(chat.messages);
    final ends = runEnds(chat.messages);
    final now = DateTime.now();
    return ConversationState(
      title: person ?? ai,
      subtitle: closed
          ? 'Closed$reference'
          : notOffered
          ? brand
          : person != null
          ? '${teamName(brand)}$reference'
          : chat.status == 'awaiting_human'
          ? 'The team will reply here$reference'
          : 'The team can also help',
      brandName: brand,
      logoUrl: _config.logoUrl,
      tagline: _config.tagline,
      notice: _config.chatNotice,
      items: [
        for (final (index, message) in chat.messages.indexed) ...[
          if (starts[index]) DayItem(dayLabel(message.sentAt!, now)),
          if (index == joinedAt) JoinedItem(person!),
          bubbleOf(
            message,
            brand: brand,
            ai: ai,
            logoUrl: _config.logoUrl,
            head: heads[index],
            time: ends[index] ? message.sentAt : null,
          ),
        ],
        if (joinedAt == chat.messages.length) JoinedItem(person!),
        for (final pending in chat.pending)
          BubbleItem(
            id: 'pending:${pending.clientId}',
            text: pending.content,
            mine: true,
            status: pending.failed ? BubbleStatus.failed : BubbleStatus.sending,
            clientId: pending.clientId,
          ),
        if (chat.typing case final typing?)
          TypingItem(
            ai: typing.by == TypingBy.ai,
            name: typing.by == TypingBy.ai
                ? ai
                : switch (typing.name?.trim()) {
                    final String name when name.isNotEmpty => name,
                    _ => teamName(brand),
                  },
            brand: brand,
            logoUrl: _config.logoUrl,
          ),
      ],
      choices: ended == null ? chat.options : const [],
      confirming: confirming,
      offerTeam: ended == null && chat.status == 'bot' && !confirming,
      // A refused chat doesn't come back, though it was reconnecting when refused.
      reconnecting: chat.connection == .reconnecting && !notOffered,
      limited: chat.limitedFor != null,
      endedLine: closed
          ? 'This chat was closed.'
          : ended != null && ended != 'helped' && !notOffered
          ? 'This chat has ended.'
          : null,
      closed: closed,
      notOffered: notOffered,
      showComposer: ended == null && chat.options.isEmpty,
      canAttach: chat.ticketId != null,
      placeholder: chat.humanJoined ? 'Write a message…' : 'Ask a question…',
      attachError: _attachError,
      failed: _failed,
    );
  }

  /// Opens the chat, or a new one when asked to.
  Future<void> load() async {
    _failed = false;
    notifyListeners();
    try {
      if (_fresh) {
        _fresh = false;
        await _client.startNew();
      }
      // Opened again, the chat asks for what it may have missed (app feedback spec §3).
      await _client.start(refresh: true);
    } on Object catch (error) {
      _log.fine('The conversation could not open: $error');
      _failed = true;
    }
    notifyListeners();
  }

  /// Sends the customer's message.
  Future<void> send(String text) => _client.send(text.trim());

  /// Sends a message the server refused again.
  Future<void> resend(String clientId) => _client.resend(clientId);

  /// Asks for the conversation again, on pull-to-refresh.
  Future<void> refresh() => _client.sync();

  /// Answers a choice.
  Future<void> choose(String key) => _client.choose(key);

  /// Answers "Did this solve it?" with That solved it.
  Future<void> solved() => _client.confirm(solved: true);

  /// Asks for a person on the team.
  Future<void> talkToPerson() => _client.talkToPerson();

  /// Starts a new conversation.
  Future<void> startNew() => _client.startNew();

  /// Picks a photo or a file and attaches it to the conversation's ticket, when it is
  /// one the API takes.
  Future<void> attach(AttachFrom from) async {
    final ticketId = _client.conversation.value.ticketId;
    if (ticketId == null) return;
    _attachError = null;
    notifyListeners();
    final file = await _pick(from);
    if (file == null) return;
    if (!attachmentTypes.contains(file.contentType)) {
      _attachError = 'Photos and PDFs only.';
    } else if (file.bytes.length > maxAttachmentBytes) {
      _attachError = 'Files can be up to 10 MB.';
    } else {
      try {
        await _client.attach(ticketId, [file]);
      } on Object catch (error) {
        _log.fine('The attachment did not go: $error');
        _attachError = 'Something went wrong here.';
      }
    }
    notifyListeners();
  }

  void _changed() {
    _markRead();
    notifyListeners();
  }

  /// The chat on screen is read as far as its newest message, at the server's time rather
  /// than the phone's clock (app feedback, second round, spec §4).
  void _markRead() {
    final chat = _client.conversation.value;
    final at = chat.messages.lastOrNull?.sentAt;
    if (chat.ticketId case final id? when at != null) {
      unawaited(_client.markSeenAt(id, at));
    }
  }

  @override
  void dispose() {
    _client.conversation.removeListener(_changed);
    super.dispose();
  }
}

/// Which messages open a run of the bot's, and so carry its tile and name: the bot's
/// first, one after anyone else's, and one whose kind (the AI's or not) changes.
List<bool> botHeads(List<ChatMessage> messages) => [
  for (final (index, message) in messages.indexed)
    message.senderType == SenderType.bot &&
        (index == 0 ||
            messages[index - 1].senderType != SenderType.bot ||
            (messages[index - 1].aiWritten == true) !=
                (message.aiWritten == true)),
];

/// A message as a bubble: a person's under their name; the bot's, when it [head]s a run,
/// under the brand's tile ([logoUrl], or the initial of [brand]) and the bot's name [ai].
BubbleItem bubbleOf(
  ChatMessage message, {
  required String brand,
  required String ai,
  String? logoUrl,
  bool head = false,
  DateTime? time,
}) {
  final bot = message.senderType == SenderType.bot;
  return BubbleItem(
    id: message.id,
    text: message.content,
    mine: message.senderType == SenderType.endUser,
    label: switch (message.senderType) {
      .endUser => null,
      .bot => head ? ai : null,
      _ => speakerName(
        message.senderType,
        message.senderDisplayName,
        brand: brand,
        aiName: ai,
      ),
    },
    head: bot && head,
    ai: bot && message.aiWritten == true,
    brand: bot ? brand : null,
    logoUrl: bot ? logoUrl : null,
    sources: [for (final source in message.botSources) source.title],
    files: message.attachments,
    time: time,
  );
}
