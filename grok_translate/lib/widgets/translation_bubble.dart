import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';

import '../models/conversation_models.dart';
import '../theme/app_theme.dart';

/// Card bubble matching the Babelfish design with speaker differentiation,
/// language flags, Copy, Replay (with playing state), and Fullscreen "Show" card:
///
///   🇫🇷 French → 🇺🇸 English                     4:42 PM  📋 ⤢ ▷
///   Oui, ça va. Et vous?           ← italic grey (original)
///   Yeah, I'm good. How about you? ← large dark (translation)
class TranslationBubble extends StatelessWidget {
  const TranslationBubble({
    super.key,
    required this.message,
    this.showTranslationText = true,
    this.onReplay,
    this.isReplaying = false,
  });

  final TranslationMessage message;
  final bool showTranslationText;
  final VoidCallback? onReplay;
  final bool isReplaying;

  static String _flagFor(String langName) {
    final lower = langName.trim().toLowerCase();
    for (final l in kSupportedLanguages) {
      if (l.code != 'auto' && l.name.toLowerCase() == lower) {
        return '${l.flag} ';
      }
    }
    return '';
  }

  void _copy(BuildContext context) {
    Clipboard.setData(ClipboardData(text: message.translatedText));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Translation copied'),
        duration: Duration(seconds: 1),
      ),
    );
  }

  void _openFullscreen(BuildContext context) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.85),
      builder: (_) => _FullscreenCardDialog(
        message: message,
        onReplay: onReplay,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isMine = message.speaker == Speaker.user1;

    final fromLabel = message.fromLanguage.isNotEmpty
        ? '${_flagFor(message.fromLanguage)}${message.fromLanguage}'
        : '';
    final toLabel = '${_flagFor(message.toLanguage)}${message.toLanguage}';
    final langLabel = fromLabel.isNotEmpty ? '$fromLabel → $toLabel' : toLabel;

    return Padding(
      padding: EdgeInsets.fromLTRB(isMine ? 28 : 14, 5, isMine ? 14 : 28, 5),
      child: Container(
        decoration: BoxDecoration(
          color: isMine
              ? const Color(0xFFFFF8FC)
              : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isMine ? 18 : 6),
            bottomRight: Radius.circular(isMine ? 6 : 18),
          ),
          border: Border.all(
            color: isMine
                ? AppTheme.magenta.withValues(alpha: 0.22)
                : Colors.black.withValues(alpha: 0.05),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 12, 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Header row ──────────────────────────────────────────────
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: isMine ? AppTheme.magenta : const Color(0xFF3A86FF),
                      shape: BoxShape.circle,
                    ),
                  ),
                  Flexible(
                    child: Text(
                      langLabel,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: const Color(0xFF777777),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    DateFormat.jm().format(message.timestamp),
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: const Color(0xFF999999)),
                  ),
                  const SizedBox(width: 6),
                  if (showTranslationText) ...[
                    _BubbleIconBtn(
                      icon: Icons.copy_rounded,
                      tooltip: 'Copy',
                      onTap: () => _copy(context),
                    ),
                    const SizedBox(width: 4),
                    _BubbleIconBtn(
                      icon: Icons.open_in_full_rounded,
                      tooltip: 'Show fullscreen',
                      onTap: () => _openFullscreen(context),
                    ),
                  ],
                  if (onReplay != null) ...[
                    const SizedBox(width: 4),
                    _BubbleIconBtn(
                      icon: isReplaying
                          ? Icons.volume_up_rounded
                          : Icons.play_arrow_rounded,
                      tooltip: isReplaying ? 'Playing…' : 'Replay audio',
                      highlighted: isReplaying,
                      onTap: onReplay!,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 7),

              if (showTranslationText) ...[
                if (message.originalText.isNotEmpty) ...[
                  Text(
                    message.originalText,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: const Color(0xFF888888),
                      fontStyle: FontStyle.italic,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 5),
                ],
                Text(
                  message.translatedText,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: const Color(0xFF1A1A1A),
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                  ),
                ),
              ] else if (onReplay != null)
                Text(
                  'Translation (audio only)',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: const Color(0xFF888888),
                    fontStyle: FontStyle.italic,
                  ),
                ),
            ],
          ),
        ),
      ),
    )
        .animate()
        .slideY(begin: 0.16, end: 0, duration: 220.ms, curve: Curves.easeOut)
        .fadeIn(duration: 200.ms);
  }
}

class _BubbleIconBtn extends StatelessWidget {
  const _BubbleIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: highlighted ? AppTheme.magenta : AppTheme.cream,
            shape: BoxShape.circle,
          ),
          child: Icon(
            icon,
            size: 15,
            color: highlighted ? Colors.white : const Color(0xFF555555),
          ),
        ),
      ),
    );
  }
}

/// High-contrast fullscreen "Show to partner" modal with 180° flip toggle.
class _FullscreenCardDialog extends StatefulWidget {
  const _FullscreenCardDialog({
    required this.message,
    this.onReplay,
  });

  final TranslationMessage message;
  final VoidCallback? onReplay;

  @override
  State<_FullscreenCardDialog> createState() => _FullscreenCardDialogState();
}

class _FullscreenCardDialogState extends State<_FullscreenCardDialog> {
  bool _flipped = false;

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: AppTheme.dark,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Row(
                children: [
                  Text(
                    '${widget.message.fromLanguage} → ${widget.message.toLanguage}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Flip 180°',
                    icon: Icon(
                      Icons.screen_rotation_alt_rounded,
                      color: _flipped ? AppTheme.magenta : Colors.white70,
                    ),
                    onPressed: () => setState(() => _flipped = !_flipped),
                  ),
                  if (widget.onReplay != null)
                    IconButton(
                      tooltip: 'Replay audio',
                      icon: const Icon(Icons.volume_up_rounded,
                          color: Colors.white70),
                      onPressed: widget.onReplay,
                    ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Expanded(
                child: Center(
                  child: RotatedBox(
                    quarterTurns: _flipped ? 2 : 0,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.message.translatedText,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 38,
                              fontWeight: FontWeight.w600,
                              height: 1.25,
                            ),
                          ),
                          if (widget.message.originalText.isNotEmpty) ...[
                            const SizedBox(height: 24),
                            Text(
                              widget.message.originalText,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.55),
                                fontSize: 18,
                                fontStyle: FontStyle.italic,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
