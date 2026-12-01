import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';

import '../models/conversation_models.dart';
import '../theme/app_theme.dart';

/// Ableton-inspired dark studio clip card for each translated utterance:
///
///  ┃ 🇫🇷 FRENCH → 🇺🇸 ENGLISH                   4:42 PM  [📋] [⤢] [▷]
///  ┃ Oui, ça va. Et vous?           ← muted italic (original)
///  ┃ Yeah, I'm good. How about you? ← crisp off-white (translation)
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
      barrierColor: Colors.black.withValues(alpha: 0.92),
      builder: (_) => _FullscreenCardDialog(
        message: message,
        onReplay: onReplay,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMine = message.speaker == Speaker.user1;
    final clipAccent = isMine ? AppTheme.accent : AppTheme.cyan;

    final fromLabel = message.fromLanguage.isNotEmpty
        ? '${_flagFor(message.fromLanguage)}${message.fromLanguage.toUpperCase()}'
        : '';
    final toLabel =
        '${_flagFor(message.toLanguage)}${message.toLanguage.toUpperCase()}';
    final langLabel = fromLabel.isNotEmpty ? '$fromLabel → $toLabel' : toLabel;

    return Padding(
      padding: EdgeInsets.fromLTRB(isMine ? 22 : 12, 4, isMine ? 12 : 22, 4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Container(
          decoration: BoxDecoration(
            color: isMine ? const Color(0xFF1F1E22) : AppTheme.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isReplaying
                  ? AppTheme.accent.withValues(alpha: 0.7)
                  : AppTheme.border,
            ),
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Ableton-style 3px clip track color bar
                Container(
                  width: 3,
                  color: clipAccent,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 10, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // ── Header row ────────────────────────────────────
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                langLabel,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppTheme.textSecondary,
                                  fontSize: 10,
                                  letterSpacing: 0.8,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              DateFormat.jm().format(message.timestamp),
                              style: const TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 10,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (showTranslationText) ...[
                              _ClipActionBtn(
                                icon: Icons.copy_rounded,
                                tooltip: 'Copy',
                                onTap: () => _copy(context),
                              ),
                              const SizedBox(width: 4),
                              _ClipActionBtn(
                                icon: Icons.open_in_full_rounded,
                                tooltip: 'Show fullscreen',
                                onTap: () => _openFullscreen(context),
                              ),
                            ],
                            if (onReplay != null) ...[
                              const SizedBox(width: 4),
                              _ClipActionBtn(
                                icon: isReplaying
                                    ? Icons.volume_up_rounded
                                    : Icons.play_arrow_rounded,
                                tooltip:
                                    isReplaying ? 'Playing…' : 'Replay audio',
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
                              style: const TextStyle(
                                color: AppTheme.textSecondary,
                                fontSize: 13,
                                fontStyle: FontStyle.italic,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 5),
                          ],
                          Text(
                            message.translatedText,
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w500,
                              height: 1.35,
                            ),
                          ),
                        ] else if (onReplay != null)
                          const Text(
                            'Audio clip only',
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 13,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    )
        .animate()
        .slideY(begin: 0.12, end: 0, duration: 180.ms, curve: Curves.easeOut)
        .fadeIn(duration: 180.ms);
  }
}

class _ClipActionBtn extends StatelessWidget {
  const _ClipActionBtn({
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
          duration: const Duration(milliseconds: 160),
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: highlighted ? AppTheme.accent : AppTheme.surfaceRaised,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: highlighted ? AppTheme.accent : AppTheme.border,
            ),
          ),
          child: Icon(
            icon,
            size: 14,
            color: highlighted ? AppTheme.console : AppTheme.textSecondary,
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
      backgroundColor: AppTheme.bgPure,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Row(
                children: [
                  Text(
                    '${widget.message.fromLanguage.toUpperCase()} → ${widget.message.toLanguage.toUpperCase()}',
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                      letterSpacing: 1.0,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Flip 180°',
                    icon: Icon(
                      Icons.screen_rotation_alt_rounded,
                      color:
                          _flipped ? AppTheme.accent : AppTheme.textSecondary,
                    ),
                    onPressed: () => setState(() => _flipped = !_flipped),
                  ),
                  if (widget.onReplay != null)
                    IconButton(
                      tooltip: 'Replay audio',
                      icon: const Icon(Icons.volume_up_rounded,
                          color: AppTheme.textSecondary),
                      onPressed: widget.onReplay,
                    ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded,
                        color: AppTheme.textPrimary),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const Divider(height: 1, color: AppTheme.borderSubtle),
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
                              color: AppTheme.textPrimary,
                              fontSize: 38,
                              fontWeight: FontWeight.w500,
                              height: 1.25,
                            ),
                          ),
                          if (widget.message.originalText.isNotEmpty) ...[
                            const SizedBox(height: 24),
                            Text(
                              widget.message.originalText,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 17,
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
