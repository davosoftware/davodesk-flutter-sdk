import 'package:material_ui/material_ui.dart';

import '../features/conversation/conversation_view_model.dart';
import '../theme.dart';
import '../when.dart';
import 'brand_tile.dart';

/// The line above a day's first message, small and centred (app feedback, third round,
/// spec §2).
class DayLine extends StatelessWidget {
  /// Creates the line saying [label].
  const DayLine(this.label, {super.key});

  /// "Today", "Yesterday", or the date.
  final String label;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      label,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: SupportColors.of(context).ink3,
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// One message: the customer's on the right in the accent; everyone else's on the left,
/// a person's under their name, and the first of a run of the bot's under the brand's
/// tile, the bot's name and ✦ when the AI wrote it; with the articles it came from.
class MessageBubble extends StatelessWidget {
  /// Creates the bubble for [item], at most [maxWidth] wide.
  const MessageBubble({
    super.key,
    required this.item,
    required this.maxWidth,
    this.onOpenFile,
    this.onResend,
  });

  /// The message.
  final BubbleItem item;

  /// The widest the bubble may be.
  final double maxWidth;

  /// Opens one of the message's files.
  final void Function(String url)? onOpenFile;

  /// Sends a message the server refused again, by its client id.
  final void Function(String clientId)? onResend;

  @override
  Widget build(BuildContext context) {
    final colors = SupportColors.of(context);
    final dark = colors.brightness == Brightness.dark;
    final small = TextStyle(color: colors.ink3, fontSize: 11.5);
    // Under a run's last message, on its side (app feedback, third round, spec §2).
    final time = switch (item.time) {
      final at? => Text(timeLabel(context, at), style: small),
      null => null,
    };
    if (item.mine) {
      final bubble = Align(
        alignment: AlignmentDirectional.centerEnd,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth * 0.78),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: colors.accent,
              borderRadius: BorderRadiusDirectional.only(
                topStart: colors.bend(14),
                topEnd: colors.bend(4),
                bottomStart: colors.bend(14),
                bottomEnd: colors.bend(14),
              ),
            ),
            child: Text(
              item.text,
              style: TextStyle(color: colors.onAccent, fontSize: 13.5),
            ),
          ),
        ),
      );
      if (item.status == BubbleStatus.sent) {
        if (time == null) return bubble;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 2,
          children: [bubble, time],
        );
      }
      // On its way, or refused (app feedback spec §1): no time yet.
      final clientId = item.clientId;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 2,
        children: [
          Opacity(opacity: 0.7, child: bubble),
          if (item.status == BubbleStatus.sending)
            Text('Sending…', style: small)
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Text('Not sent', style: small.copyWith(color: colors.warn)),
                TextButton(
                  onPressed: clientId == null || onResend == null
                      ? null
                      : () => onResend!(clientId),
                  style: TextButton.styleFrom(
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  child: const Text('Retry', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
        ],
      );
    }
    final label = item.label;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth * 0.84),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (label != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 2, bottom: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    if (item.head)
                      // The bot's name follows, so the tile says nothing to a screen reader.
                      ExcludeSemantics(
                        child: BrandTile(
                          logoUrl: item.logoUrl,
                          name: item.brand ?? label,
                          size: 18,
                        ),
                      )
                    else
                      Container(
                        width: 18,
                        height: 18,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.accentSoft,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          label.isEmpty
                              ? '?'
                              : label.characters.first.toUpperCase(),
                          style: TextStyle(
                            color: colors.accentInk,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.ink,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (item.head && item.ai)
                      Text(
                        '✦',
                        semanticsLabel: 'Written by AI',
                        style: TextStyle(
                          color: colors.accentInk,
                          fontSize: 12,
                          height: 1,
                        ),
                      ),
                  ],
                ),
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: Color.lerp(colors.paper, colors.ink, dark ? 0.08 : 0.05),
                borderRadius: BorderRadiusDirectional.only(
                  topStart: colors.bend(4),
                  topEnd: colors.bend(14),
                  bottomStart: colors.bend(14),
                  bottomEnd: colors.bend(14),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.text,
                    style: TextStyle(
                      color: colors.ink,
                      fontSize: 13.5,
                      height: 1.4,
                    ),
                  ),
                  if (item.sources.isNotEmpty || item.files.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final title in item.sources)
                            _Tag(text: title, icon: Icons.article_outlined),
                          for (final file in item.files)
                            _Tag(
                              text: file.name ?? 'File',
                              icon: Icons.attach_file_rounded,
                              onTap: onOpenFile == null
                                  ? null
                                  : () => onOpenFile!(file.url),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (time != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 2, top: 2),
                child: time,
              ),
          ],
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.icon, this.onTap});

  final String text;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SupportColors.of(context);
    final tag = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.paper,
        borderRadius: colors.corner(999),
        border: Border.all(color: colors.rule),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Icon(icon, size: 13, color: colors.accentInk),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colors.ink2, fontSize: 12),
            ),
          ),
        ],
      ),
    );
    return onTap == null
        ? tag
        : InkWell(onTap: onTap, borderRadius: colors.corner(999), child: tag);
  }
}
