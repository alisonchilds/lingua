import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../controllers/conversation_controller.dart';
import '../models/conversation_models.dart';
import '../models/session_history.dart';
import '../router/app_router.dart';
import '../theme/app_theme.dart';
import '../widgets/translation_bubble.dart';

class ConversationScreen extends ConsumerStatefulWidget {
  const ConversationScreen({super.key});

  @override
  ConsumerState<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends ConsumerState<ConversationScreen> {
  final _translateScrollController = ScrollController();
  final _subtitlesScrollController = ScrollController();
  // 0 = Translate, 1 = Subtitles, 2 = History, 3 = Discover
  int _currentTab = 0;

  // UI view modes
  bool _faceToFaceMode = false;
  double _subtitleFontSize = 28.0;
  bool _subtitleBlackoutMode = false;

  // Test input
  final _testInputController = TextEditingController();
  bool _showTestInput = false;

  void _startSession() {
    ref.read(conversationControllerProvider.notifier).startSession();
  }

  @override
  void dispose() {
    _translateScrollController.dispose();
    _subtitlesScrollController.dispose();
    _testInputController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    final ctrl = _currentTab == 1
        ? _subtitlesScrollController
        : _translateScrollController;
    if (ctrl.hasClients) {
      ctrl.animateTo(
        ctrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _endSession() async {
    await ref.read(conversationControllerProvider.notifier).endSession();
  }

  Future<void> _onTabChanged(int index) async {
    if (index == _currentTab) return;
    final notifier = ref.read(conversationControllerProvider.notifier);
    final isActive =
        ref.read(conversationControllerProvider).isSessionActive;
    if (isActive) await notifier.endSession();

    if (index == 0) notifier.setAppMode(AppMode.translator);
    if (index == 1) notifier.setAppMode(AppMode.subtitles);

    setState(() => _currentTab = index);
  }

  Future<void> _speakDiscoverPhrase(String phrase) async {
    final notifier = ref.read(conversationControllerProvider.notifier);
    if (!notifier.hasPartnerLanguage) {
      final cfg = ref.read(conversationControllerProvider).languageConfig ??
          const LanguageConfig();
      final picked = await showModalBottomSheet<SupportedLanguage>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (ctx) => _LanguagePickerSheet(
          title: 'Translate phrase to…',
          selectedCode: cfg.lang2Code,
          showAuto: false,
          onSelect: (lang) => Navigator.of(ctx).pop(lang),
        ),
      );
      if (picked == null || !mounted) return;
      notifier.setLanguageConfig(
        cfg.copyWith(
          lang2Code: picked.code,
          lang2Name: picked.name,
          autoDetect: false,
        ),
      );
    }

    if (!mounted) return;
    notifier.setAppMode(AppMode.translator);
    setState(() => _currentTab = 0);
    await notifier.speakPhrase(phrase);
  }

  void _submitTestInput() {
    final text = _testInputController.text.trim();
    if (text.isEmpty) return;
    ref.read(conversationControllerProvider.notifier).translateText(text);
    _testInputController.clear();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(conversationControllerProvider);
    final controller = ref.read(conversationControllerProvider.notifier);

    ref.listen(conversationControllerProvider, (prev, next) {
      if ((prev?.messages.length ?? 0) < next.messages.length) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
      }
      final autoMode = next.languageConfig?.autoDetect ?? true;
      if (autoMode &&
          prev?.detectedLang2 == null &&
          next.detectedLang2 != null &&
          mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Detected partner language: ${next.detectedLang2}'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    });

    return Scaffold(
      backgroundColor:
          (_currentTab == 1 && _subtitleBlackoutMode)
              ? AppTheme.bgPure
              : AppTheme.bg,
      appBar: _BabelfishAppBar(
        state: state,
        showFaceToFaceToggle: _currentTab == 0,
        faceToFaceMode: _faceToFaceMode,
        onToggleFaceToFace: () =>
            setState(() => _faceToFaceMode = !_faceToFaceMode),
        onSettings: () => context.push(AppRouter.pathSettings),
        onEnd: state.isSessionActive ? _endSession : null,
      ),
      body: IndexedStack(
        index: _currentTab,
        children: [
          // ── Tab 0: Translate ─────────────────────────────────────────────
          _TranslateTab(
            state: state,
            scrollController: _translateScrollController,
            faceToFaceMode: _faceToFaceMode,
            showTestInput: _showTestInput,
            testInputController: _testInputController,
            onToggleTest: () => setState(() => _showTestInput = !_showTestInput),
            onSubmitTest: _submitTestInput,
            onStart: _startSession,
            isMutedListenable: controller.isMutedNotifier,
            micLevelListenable: controller.micLevelNotifier,
            replayingIdListenable: controller.replayingMessageIdNotifier,
            onToggleMute: controller.toggleMute,
            hasAudio: controller.hasAudio,
            onReplay: controller.replayMessage,
          ),
          // ── Tab 1: Subtitles ──────────────────────────────────────────────
          _SubtitlesTab(
            state: state,
            scrollController: _subtitlesScrollController,
            fontSize: _subtitleFontSize,
            blackoutMode: _subtitleBlackoutMode,
            onFontSizeDelta: (delta) => setState(() {
              _subtitleFontSize = (_subtitleFontSize + delta).clamp(20.0, 42.0);
            }),
            onToggleBlackoutMode: () =>
                setState(() => _subtitleBlackoutMode = !_subtitleBlackoutMode),
            onStart: _startSession,
            subtitleLanguageListenable: controller.subtitleLanguageNotifier,
            onSelectSubtitleLanguage: (lang) =>
                controller.setSubtitleLanguage(lang.code, lang.name),
            isMutedListenable: controller.isMutedNotifier,
            micLevelListenable: controller.micLevelNotifier,
            onToggleMute: controller.toggleMute,
          ),
          // ── Tab 2: History ────────────────────────────────────────────────
          const _HistoryTab(),
          // ── Tab 3: Discover ───────────────────────────────────────────────
          _DiscoverTab(onSpeakPhrase: _speakDiscoverPhrase),
        ],
      ),
      bottomNavigationBar: _BabelfishBottomNav(
        currentIndex: _currentTab,
        onTap: _onTabChanged,
      ),
    );
  }
}

// ── Top studio console bar ─────────────────────────────────────────────────────

class _BabelfishAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _BabelfishAppBar({
    required this.state,
    required this.showFaceToFaceToggle,
    required this.faceToFaceMode,
    required this.onToggleFaceToFace,
    required this.onSettings,
    this.onEnd,
  });
  final ConversationState state;
  final bool showFaceToFaceToggle;
  final bool faceToFaceMode;
  final VoidCallback onToggleFaceToFace;
  final VoidCallback onSettings;
  final VoidCallback? onEnd;

  @override
  Size get preferredSize => const Size.fromHeight(54);

  @override
  Widget build(BuildContext context) {
    final ledColor = !state.isSessionActive
        ? null
        : state.isConnected
            ? AppTheme.meterGreen
            : AppTheme.meterAmber;

    return AppBar(
      backgroundColor: AppTheme.console,
      toolbarHeight: 54,
      leading: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _BabelfishMark(),
            const SizedBox(width: 10),
            const Text(
              'BABELFISH',
              style: TextStyle(
                color: AppTheme.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
                letterSpacing: 1.6,
              ),
            ),
            if (ledColor != null) ...[
              const SizedBox(width: 8),
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: ledColor,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: ledColor.withValues(alpha: 0.7),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      leadingWidth: 196,
      actions: [
        if (showFaceToFaceToggle)
          IconButton(
            onPressed: onToggleFaceToFace,
            tooltip: faceToFaceMode
                ? 'Exit face-to-face split view'
                : 'Face-to-face split view',
            icon: _SplitScreenIcon(
              color:
                  faceToFaceMode ? AppTheme.accent : AppTheme.textSecondary,
            ),
          ),
        if (onEnd != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Tooltip(
              message: 'Stop session',
              child: GestureDetector(
                onTap: onEnd,
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppTheme.redEnd.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: AppTheme.redEnd.withValues(alpha: 0.5),
                    ),
                  ),
                  child: const Icon(
                    Icons.stop_rounded,
                    color: AppTheme.redEnd,
                    size: 18,
                  ),
                ),
              ),
            ),
          ),
        IconButton(
          icon: const Icon(Icons.tune_rounded,
              color: AppTheme.textSecondary, size: 21),
          tooltip: 'Preferences',
          onPressed: onSettings,
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}

/// Minimal geometric audio-bars emblem in the style of Ableton Live.
class _BabelfishMark extends StatelessWidget {
  const _BabelfishMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _markBar(10, AppTheme.textPrimary),
          const SizedBox(width: 2.2),
          _markBar(15, AppTheme.textPrimary),
          const SizedBox(width: 2.2),
          _markBar(12, AppTheme.accent),
          const SizedBox(width: 2.2),
          _markBar(7, AppTheme.textSecondary),
        ],
      ),
    );
  }

  Widget _markBar(double height, Color color) => Container(
        width: 2.4,
        height: height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(1),
        ),
      );
}

/// Custom split-screen icon: outlined (line) pane on top, filled pane on bottom.
class _SplitScreenIcon extends StatelessWidget {
  const _SplitScreenIcon({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 21,
      height: 21,
      child: CustomPaint(painter: _SplitScreenIconPainter(color)),
    );
  }
}

class _SplitScreenIconPainter extends CustomPainter {
  _SplitScreenIconPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 1.7;
    const halfStroke = strokeWidth / 2;
    const hPad = 2.0;
    const vPad = 2.5;
    const gap = 2.6;

    final paneWidth = size.width - hPad * 2;
    final paneHeight = (size.height - vPad * 2 - gap) / 2;

    // Top pane — outlined (line version)
    final topRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        hPad + halfStroke,
        vPad + halfStroke,
        paneWidth - strokeWidth,
        paneHeight - strokeWidth,
      ),
      const Radius.circular(1.8),
    );
    canvas.drawRRect(
      topRect,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    // Bottom pane — solid fill version
    final bottomRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(hPad, vPad + paneHeight + gap, paneWidth, paneHeight),
      const Radius.circular(2.2),
    );
    canvas.drawRRect(
      bottomRect,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(_SplitScreenIconPainter oldDelegate) =>
      oldDelegate.color != color;
}

// ── Translate tab ──────────────────────────────────────────────────────────────

class _TranslateTab extends StatelessWidget {
  const _TranslateTab({
    required this.state,
    required this.scrollController,
    required this.faceToFaceMode,
    required this.showTestInput,
    required this.testInputController,
    required this.onToggleTest,
    required this.onSubmitTest,
    required this.onStart,
    required this.isMutedListenable,
    required this.micLevelListenable,
    required this.replayingIdListenable,
    required this.onToggleMute,
    required this.hasAudio,
    required this.onReplay,
  });

  final ConversationState state;
  final ScrollController scrollController;
  final bool faceToFaceMode;
  final bool showTestInput;
  final TextEditingController testInputController;
  final VoidCallback? onToggleTest;
  final VoidCallback onSubmitTest;
  final VoidCallback onStart;
  final ValueListenable<bool> isMutedListenable;
  final ValueListenable<double> micLevelListenable;
  final ValueListenable<String?> replayingIdListenable;
  final VoidCallback onToggleMute;
  final bool Function(String id) hasAudio;
  final void Function(String id) onReplay;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _LanguagePills(state: state),
        if (state.status == ConversationStatus.error &&
            state.errorMessage != null)
          _ErrorBanner(message: state.errorMessage!),
        if (state.isSessionActive && !state.isConnected)
          const _ReconnectBanner(),
        Expanded(
          child: faceToFaceMode
              ? _FaceToFaceView(
                  state: state,
                  onStart: onStart,
                  micLevelListenable: micLevelListenable,
                )
              : (state.messages.isEmpty &&
                      (!_showLiveText(state) ||
                          state.partialTranscript.isEmpty))
                  ? _ListenEmptyState(
                      status: state.status,
                      isSessionActive: state.isSessionActive,
                      micLevelListenable: micLevelListenable,
                      onStart: onStart,
                    )
                  : _MessageList(
                      messages: state.messages,
                      scrollController: scrollController,
                      partialTranscript:
                          _showLiveText(state) ? state.partialTranscript : '',
                      showTranslationText: _showLiveText(state),
                      hasAudio: hasAudio,
                      onReplay: onReplay,
                      replayingIdListenable: replayingIdListenable,
                    ),
        ),
        if (kDebugMode && showTestInput)
          _TestInputBar(
            controller: testInputController,
            onSubmit: onSubmitTest,
            isActive: state.isSessionActive,
          ),
        _StatusBar(
          status: state.status,
          isSessionActive: state.isSessionActive,
          isMutedListenable: isMutedListenable,
          micLevelListenable: micLevelListenable,
          onToggleMute: onToggleMute,
          onToggleTest: kDebugMode ? onToggleTest : null,
          showTestInput: showTestInput,
        ),
      ],
    );
  }

  static bool _showLiveText(ConversationState state) => state.subtitlesEnabled;
}

// ── Face-to-Face 180° split view ───────────────────────────────────────────────

class _FaceToFaceView extends StatelessWidget {
  const _FaceToFaceView({
    required this.state,
    required this.onStart,
    required this.micLevelListenable,
  });

  final ConversationState state;
  final VoidCallback onStart;
  final ValueListenable<double> micLevelListenable;

  @override
  Widget build(BuildContext context) {
    final cfg = state.languageConfig ?? const LanguageConfig();
    final lang1 = cfg.lang1Name;
    final lang2 =
        cfg.autoDetect ? (state.detectedLang2 ?? 'Partner') : cfg.lang2Name;

    final partnerMsgs =
        state.messages.where((m) => m.speaker == Speaker.user1).toList();
    final myMsgs =
        state.messages.where((m) => m.speaker == Speaker.user2).toList();

    final lastForPartner = partnerMsgs.isNotEmpty ? partnerMsgs.last : null;
    final lastForMe = myMsgs.isNotEmpty ? myMsgs.last : null;

    return Column(
      children: [
        Expanded(
          child: RotatedBox(
            quarterTurns: 2,
            child: _SplitHalf(
              langLabel: lang2,
              accentColor: AppTheme.cyan,
              primaryText: lastForPartner?.translatedText,
              secondaryText: lastForPartner?.originalText,
              placeholder: state.isSessionActive
                  ? 'Listening…'
                  : 'Waiting for translation',
            ),
          ),
        ),
        Container(
          decoration: const BoxDecoration(
            color: AppTheme.console,
            border: Border.symmetric(
              horizontal: BorderSide(color: AppTheme.border),
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'SPLIT MONITOR',
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.3,
                ),
              ),
              if (!state.isSessionActive) ...[
                const SizedBox(width: 14),
                GestureDetector(
                  onTap: onStart,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppTheme.accent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.mic_rounded,
                            color: AppTheme.console, size: 13),
                        SizedBox(width: 5),
                        Text(
                          'START',
                          style: TextStyle(
                            color: AppTheme.console,
                            fontSize: 10.5,
                            letterSpacing: 0.8,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else ...[
                const SizedBox(width: 14),
                _StudioLevelMeter(
                  levelListenable: micLevelListenable,
                  active: state.status == ConversationStatus.listening,
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: _SplitHalf(
            langLabel: lang1,
            accentColor: AppTheme.accent,
            primaryText: lastForMe?.translatedText,
            secondaryText: lastForMe?.originalText,
            placeholder: state.isSessionActive
                ? (state.partialTranscript.isNotEmpty
                    ? state.partialTranscript
                    : 'Listening…')
                : 'Tap Start to begin',
          ),
        ),
      ],
    );
  }
}

class _SplitHalf extends StatelessWidget {
  const _SplitHalf({
    required this.langLabel,
    required this.accentColor,
    required this.primaryText,
    required this.secondaryText,
    required this.placeholder,
  });

  final String langLabel;
  final Color accentColor;
  final String? primaryText;
  final String? secondaryText;
  final String placeholder;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppTheme.bg,
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: accentColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                langLabel.toUpperCase(),
                style: const TextStyle(
                  fontSize: 10.5,
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
          Expanded(
            child: Center(
              child: primaryText != null && primaryText!.isNotEmpty
                  ? SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            primaryText!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 25,
                              fontWeight: FontWeight.w500,
                              color: AppTheme.textPrimary,
                              height: 1.3,
                            ),
                          ),
                          if (secondaryText != null &&
                              secondaryText!.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              secondaryText!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontStyle: FontStyle.italic,
                                color: AppTheme.textMuted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  : Text(
                      placeholder,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16,
                        color: AppTheme.textMuted,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Language control strip ─────────────────────────────────────────────────────

class _LanguagePills extends ConsumerWidget {
  const _LanguagePills({required this.state});
  final ConversationState state;

  void _pick(BuildContext context, WidgetRef ref, {required bool isLeft}) {
    final cfg = state.languageConfig ?? const LanguageConfig();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _LanguagePickerSheet(
        title: isLeft ? 'My Language' : 'Partner\'s Language',
        selectedCode: isLeft ? cfg.lang1Code : cfg.lang2Code,
        showAuto: !isLeft,
        onSelect: (lang) {
          Navigator.of(context).pop();
          final notifier = ref.read(conversationControllerProvider.notifier);
          final newCfg = isLeft
              ? cfg.copyWith(
                  lang1Code: lang.code,
                  lang1Name: lang.name,
                  autoDetect: cfg.lang2Code == 'auto',
                )
              : cfg.copyWith(
                  lang2Code: lang.code,
                  lang2Name: lang.name,
                  autoDetect: lang.code == 'auto',
                );
          notifier.setLanguageConfig(newCfg);
          if (isLeft && lang.code != 'auto') {
            ref
                .read(preferencesServiceProvider)
                .setMyLanguage(lang.code, lang.name);
          }
        },
      ),
    );
  }

  void _swap(WidgetRef ref) {
    final cfg = state.languageConfig ?? const LanguageConfig();
    if (cfg.autoDetect || cfg.lang1Code == 'auto' || cfg.lang2Code == 'auto') {
      return;
    }
    final swapped = cfg.copyWith(
      lang1Code: cfg.lang2Code,
      lang1Name: cfg.lang2Name,
      lang2Code: cfg.lang1Code,
      lang2Name: cfg.lang1Name,
      autoDetect: false,
    );
    ref
        .read(conversationControllerProvider.notifier)
        .setLanguageConfig(swapped);
    ref
        .read(preferencesServiceProvider)
        .setMyLanguage(swapped.lang1Code, swapped.lang1Name);
  }

  static String _flagFor(String name) {
    final lower = name.trim().toLowerCase();
    for (final l in kSupportedLanguages) {
      if (l.code != 'auto' && l.name.toLowerCase() == lower) {
        return '${l.flag} ';
      }
    }
    return '';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = state.languageConfig ?? const LanguageConfig();

    final myLang = ref.read(preferencesServiceProvider).getMyLanguageName();
    final lang1 = cfg.lang1Name == 'Auto Detect' ? myLang : cfg.lang1Name;
    final lang2 =
        cfg.autoDetect ? (state.detectedLang2 ?? 'Auto') : cfg.lang2Name;
    final canSwap =
        !cfg.autoDetect && cfg.lang1Code != 'auto' && cfg.lang2Code != 'auto';

    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.console,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _ControlPill(
            label: '${_flagFor(lang1)}$lang1',
            dotColor: AppTheme.accent,
            onTap: () => _pick(context, ref, isLeft: true),
          ),
          GestureDetector(
            onTap: canSwap ? () => _swap(ref) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Icon(
                Icons.swap_horiz_rounded,
                color: canSwap ? AppTheme.textSecondary : AppTheme.textMuted,
                size: 19,
              ),
            ),
          ),
          _ControlPill(
            label: lang2 == 'Auto' ? '🌐 Auto' : '${_flagFor(lang2)}$lang2',
            dotColor: AppTheme.cyan,
            onTap: () => _pick(context, ref, isLeft: false),
          ),
        ],
      ),
    );
  }
}

class _ControlPill extends StatelessWidget {
  const _ControlPill({
    required this.label,
    required this.onTap,
    this.dotColor,
  });
  final String label;
  final VoidCallback onTap;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(
                width: 5,
                height: 5,
                margin: const EdgeInsets.only(right: 7),
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
            ],
            Text(
              label,
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.keyboard_arrow_down_rounded,
                color: AppTheme.textMuted, size: 15),
          ],
        ),
      ),
    );
  }
}

// ── Dark language picker sheet ─────────────────────────────────────────────────

class _LanguagePickerSheet extends StatefulWidget {
  const _LanguagePickerSheet({
    required this.title,
    required this.selectedCode,
    required this.onSelect,
    this.showAuto = true,
  });
  final String title;
  final String selectedCode;
  final void Function(SupportedLanguage lang) onSelect;
  final bool showAuto;

  @override
  State<_LanguagePickerSheet> createState() => _LanguagePickerSheetState();
}

class _LanguagePickerSheetState extends State<_LanguagePickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final filtered = kSupportedLanguages
        .where((l) =>
            (widget.showAuto || l.code != 'auto') &&
            l.name.toLowerCase().contains(_query.toLowerCase()))
        .toList();

    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 8),
            width: 34,
            height: 3.5,
            decoration: BoxDecoration(
              color: AppTheme.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Text(
              widget.title.toUpperCase(),
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 11.5,
                letterSpacing: 1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              autofocus: true,
              style: const TextStyle(color: AppTheme.textPrimary, fontSize: 14),
              decoration: const InputDecoration(
                hintText: 'Search language…',
                prefixIcon: Icon(Icons.search_rounded, size: 19),
                contentPadding: EdgeInsets.symmetric(vertical: 10),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.45),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: filtered.length,
              itemBuilder: (_, i) {
                final lang = filtered[i];
                final selected = lang.code == widget.selectedCode;
                return ListTile(
                  leading:
                      Text(lang.flag, style: const TextStyle(fontSize: 20)),
                  title: Text(
                    lang.name,
                    style: TextStyle(
                      color:
                          selected ? AppTheme.accent : AppTheme.textPrimary,
                      fontWeight:
                          selected ? FontWeight.w600 : FontWeight.w400,
                      fontSize: 14,
                    ),
                  ),
                  trailing: selected
                      ? const Icon(Icons.check_rounded,
                          color: AppTheme.accent, size: 18)
                      : null,
                  onTap: () => widget.onSelect(lang),
                  dense: true,
                );
              },
            ),
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }
}

// ── Ableton-inspired hardware Listen transport pad ─────────────────────────────

class _ListenEmptyState extends StatelessWidget {
  const _ListenEmptyState({
    required this.status,
    required this.isSessionActive,
    required this.micLevelListenable,
    required this.onStart,
  });
  final ConversationStatus status;
  final bool isSessionActive;
  final ValueListenable<double> micLevelListenable;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final isListening = status == ConversationStatus.listening;

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ValueListenableBuilder<double>(
            valueListenable: micLevelListenable,
            builder: (_, level, __) {
              final reactiveScale = isListening ? 1.0 + (level * 0.14) : 1.0;
              final outerRing = isSessionActive ? 156.0 + (level * 48.0) : 152.0;

              return GestureDetector(
                onTap: isSessionActive ? null : onStart,
                child: SizedBox(
                  width: 216,
                  height: 216,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Outer reactive hardware bezel ring
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 85),
                        width: outerRing,
                        height: outerRing,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isSessionActive
                              ? AppTheme.accent
                                  .withValues(alpha: 0.08 + level * 0.18)
                              : Colors.transparent,
                          border: Border.all(
                            color: isSessionActive
                                ? AppTheme.accent
                                    .withValues(alpha: 0.35 + level * 0.45)
                                : AppTheme.borderSubtle,
                            width: 1,
                          ),
                        ),
                      ),
                      // Primary machined circular pad
                      AnimatedScale(
                        scale: reactiveScale,
                        duration: const Duration(milliseconds: 75),
                        child: Container(
                          width: 126,
                          height: 126,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isSessionActive
                                ? AppTheme.accent
                                : AppTheme.surface,
                            border: Border.all(
                              color: isSessionActive
                                  ? AppTheme.accentBright
                                  : AppTheme.border,
                              width: 1.5,
                            ),
                            boxShadow: isSessionActive
                                ? [
                                    BoxShadow(
                                      color: AppTheme.accent
                                          .withValues(alpha: 0.32),
                                      blurRadius: 28,
                                      spreadRadius: 2,
                                    ),
                                  ]
                                : [],
                          ),
                          child: Icon(
                            isSessionActive
                                ? Icons.graphic_eq_rounded
                                : Icons.mic_rounded,
                            color: isSessionActive
                                ? AppTheme.console
                                : AppTheme.accent,
                            size: 46,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          if (!isSessionActive) ...[
            const SizedBox(height: 14),
            const Text(
              'TAP TO LISTEN',
              style: TextStyle(
                fontSize: 13.5,
                letterSpacing: 1.8,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              '16 KHZ · REALTIME VOICE ENGINE',
              style: TextStyle(
                fontSize: 10.5,
                letterSpacing: 1.1,
                fontWeight: FontWeight.w500,
                color: AppTheme.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Ableton channel-strip segmented LED audio meter ────────────────────────────

class _StudioLevelMeter extends StatelessWidget {
  const _StudioLevelMeter({
    required this.levelListenable,
    required this.active,
  });

  final ValueListenable<double> levelListenable;
  final bool active;

  static const _segmentCount = 9;

  Color _segmentColor(int index) {
    if (index < 5) return AppTheme.meterGreen;
    if (index < 7) return AppTheme.meterAmber;
    return AppTheme.accent;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: levelListenable,
      builder: (_, level, __) {
        final lit = active
            ? ((level * _segmentCount).ceil().clamp(level > 0.02 ? 1 : 0, _segmentCount))
            : 0;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(_segmentCount, (i) {
            final isOn = i < lit;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 60),
              margin: const EdgeInsets.symmetric(horizontal: 1.2),
              width: 3,
              height: 12,
              decoration: BoxDecoration(
                color: isOn ? _segmentColor(i) : AppTheme.surfaceRaised,
                borderRadius: BorderRadius.circular(1),
              ),
            );
          }),
        );
      },
    );
  }
}

// ── Message list ───────────────────────────────────────────────────────────────

class _MessageList extends StatelessWidget {
  const _MessageList({
    required this.messages,
    required this.scrollController,
    required this.partialTranscript,
    required this.showTranslationText,
    required this.hasAudio,
    required this.onReplay,
    required this.replayingIdListenable,
  });

  final List<TranslationMessage> messages;
  final ScrollController scrollController;
  final String partialTranscript;
  final bool showTranslationText;
  final bool Function(String id) hasAudio;
  final void Function(String id) onReplay;
  final ValueListenable<String?> replayingIdListenable;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: replayingIdListenable,
      builder: (_, replayingId, __) {
        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.only(top: 10, bottom: 16),
          children: [
            ...messages.map((msg) => TranslationBubble(
                  message: msg,
                  showTranslationText: showTranslationText,
                  onReplay: hasAudio(msg.id) ? () => onReplay(msg.id) : null,
                  isReplaying: replayingId == msg.id,
                )),
            if (partialTranscript.isNotEmpty)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                child: Text(
                  partialTranscript,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontStyle: FontStyle.italic,
                    color: AppTheme.textMuted,
                  ),
                ),
              )
                  .animate(onPlay: (c) => c.repeat(reverse: true))
                  .fade(begin: 0.4, end: 1.0, duration: 600.ms),
          ],
        );
      },
    );
  }
}

// ── Bottom transport status strip ──────────────────────────────────────────────

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.status,
    required this.isSessionActive,
    required this.isMutedListenable,
    required this.micLevelListenable,
    required this.onToggleMute,
    required this.onToggleTest,
    required this.showTestInput,
  });

  final ConversationStatus status;
  final bool isSessionActive;
  final ValueListenable<bool> isMutedListenable;
  final ValueListenable<double> micLevelListenable;
  final VoidCallback onToggleMute;
  final VoidCallback? onToggleTest;
  final bool showTestInput;

  String _statusLabel(bool isMuted) {
    if (isMuted) return 'MIC MUTED';
    return switch (status) {
      ConversationStatus.listening => 'LISTENING',
      ConversationStatus.translating => 'TRANSLATING',
      ConversationStatus.speaking => 'SPEAKING',
      ConversationStatus.error => 'ERROR',
      _ => 'STARTING',
    };
  }

  @override
  Widget build(BuildContext context) {
    if (!isSessionActive) return const SizedBox.shrink();

    return ValueListenableBuilder<bool>(
      valueListenable: isMutedListenable,
      builder: (context, isMuted, _) {
        final isListening = !isMuted && status == ConversationStatus.listening;
        final labelColor = isMuted
            ? AppTheme.textMuted
            : status == ConversationStatus.error
                ? AppTheme.errorColor
                : status == ConversationStatus.speaking
                    ? AppTheme.cyan
                    : AppTheme.accent;

        return Container(
          decoration: const BoxDecoration(
            color: AppTheme.console,
            border: Border(top: BorderSide(color: AppTheme.borderSubtle)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 9, 16, 9),
          child: Row(
            children: [
              if (onToggleTest != null)
                GestureDetector(
                  onTap: onToggleTest,
                  child: Icon(
                    showTestInput
                        ? Icons.keyboard_hide_outlined
                        : Icons.keyboard_outlined,
                    size: 19,
                    color: showTestInput
                        ? AppTheme.accent
                        : AppTheme.textMuted,
                  ),
                )
              else
                const SizedBox(width: 34),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _StudioLevelMeter(
                      levelListenable: micLevelListenable,
                      active: isListening,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      _statusLabel(isMuted),
                      style: TextStyle(
                        color: labelColor,
                        fontWeight: FontWeight.w700,
                        fontSize: 11.5,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              Tooltip(
                message: isMuted ? 'Unmute microphone' : 'Mute microphone',
                child: GestureDetector(
                  onTap: onToggleMute,
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: isMuted
                          ? AppTheme.redEnd.withValues(alpha: 0.16)
                          : AppTheme.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isMuted
                            ? AppTheme.redEnd.withValues(alpha: 0.5)
                            : AppTheme.border,
                      ),
                    ),
                    child: Icon(
                      isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                      size: 17,
                      color:
                          isMuted ? AppTheme.redEnd : AppTheme.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ── Test input bar (debug only) ────────────────────────────────────────────────

class _TestInputBar extends StatelessWidget {
  const _TestInputBar({
    required this.controller,
    required this.onSubmit,
    required this.isActive,
  });
  final TextEditingController controller;
  final VoidCallback onSubmit;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.surface,
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: AppTheme.accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
              border:
                  Border.all(color: AppTheme.accent.withValues(alpha: 0.45)),
            ),
            child: const Text('TEST',
                style: TextStyle(
                    color: AppTheme.accent,
                    fontWeight: FontWeight.bold,
                    fontSize: 9.5,
                    letterSpacing: 0.8)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              enabled: isActive,
              style:
                  const TextStyle(fontSize: 13, color: AppTheme.textPrimary),
              decoration: const InputDecoration(
                hintText: 'Type text to translate…',
                isDense: true,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSubmit(),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.send_rounded),
            iconSize: 19,
            color: AppTheme.accent,
            onPressed: isActive ? onSubmit : null,
          ),
        ],
      ),
    );
  }
}

// ── Error & reconnect banners ──────────────────────────────────────────────────

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.errorColor.withValues(alpha: 0.12),
        border: const Border(bottom: BorderSide(color: AppTheme.borderSubtle)),
      ),
      child: Text(
        message,
        style: const TextStyle(color: AppTheme.errorColor, fontSize: 12.5),
      ),
    );
  }
}

class _ReconnectBanner extends StatelessWidget {
  const _ReconnectBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.meterAmber.withValues(alpha: 0.10),
        border: const Border(bottom: BorderSide(color: AppTheme.borderSubtle)),
      ),
      child: const Row(
        children: [
          SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppTheme.meterAmber,
            ),
          ),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Reconnecting to realtime engine…',
              style: TextStyle(color: AppTheme.meterAmber, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Bottom navigation console ──────────────────────────────────────────────────

class _BabelfishBottomNav extends StatelessWidget {
  const _BabelfishBottomNav({
    required this.currentIndex,
    required this.onTap,
  });
  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.console,
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _NavItem(
                icon: Icons.translate_rounded,
                label: 'Translate',
                selected: currentIndex == 0,
                onTap: () => onTap(0),
              ),
              _NavItem(
                icon: Icons.closed_caption_outlined,
                label: 'Subtitles',
                selected: currentIndex == 1,
                onTap: () => onTap(1),
              ),
              _NavItem(
                icon: Icons.history_rounded,
                label: 'History',
                selected: currentIndex == 2,
                onTap: () => onTap(2),
              ),
              _NavItem(
                icon: Icons.explore_outlined,
                label: 'Discover',
                selected: currentIndex == 3,
                onTap: () => onTap(3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              decoration: BoxDecoration(
                color: selected ? AppTheme.surface : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected ? AppTheme.border : Colors.transparent,
                ),
              ),
              child: Icon(
                icon,
                color: selected ? AppTheme.accent : AppTheme.textMuted,
                size: 20,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color:
                    selected ? AppTheme.textPrimary : AppTheme.textMuted,
                fontSize: 10.5,
                letterSpacing: 0.3,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Subtitles tab ──────────────────────────────────────────────────────────────

class _SubtitlesTab extends StatelessWidget {
  const _SubtitlesTab({
    required this.state,
    required this.scrollController,
    required this.fontSize,
    required this.blackoutMode,
    required this.onFontSizeDelta,
    required this.onToggleBlackoutMode,
    required this.onStart,
    required this.subtitleLanguageListenable,
    required this.onSelectSubtitleLanguage,
    required this.isMutedListenable,
    required this.micLevelListenable,
    required this.onToggleMute,
  });

  final ConversationState state;
  final ScrollController scrollController;
  final double fontSize;
  final bool blackoutMode;
  final ValueChanged<double> onFontSizeDelta;
  final VoidCallback onToggleBlackoutMode;
  final VoidCallback onStart;
  final ValueListenable<SupportedLanguage> subtitleLanguageListenable;
  final ValueChanged<SupportedLanguage> onSelectSubtitleLanguage;
  final ValueListenable<bool> isMutedListenable;
  final ValueListenable<double> micLevelListenable;
  final VoidCallback onToggleMute;

  void _pickTargetLanguage(BuildContext context, String currentCode) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _LanguagePickerSheet(
        title: 'Subtitle Language',
        selectedCode: currentCode,
        showAuto: false,
        onSelect: (lang) {
          Navigator.of(ctx).pop();
          onSelectSubtitleLanguage(lang);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // ── Subtitles control strip ────────────────────────────────────────
        Container(
          decoration: const BoxDecoration(
            color: AppTheme.console,
            border: Border(bottom: BorderSide(color: AppTheme.border)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 2, 12, 12),
          child: Row(
            children: [
              const Text(
                'ANY →',
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 10.5,
                  letterSpacing: 1.0,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder<SupportedLanguage>(
                valueListenable: subtitleLanguageListenable,
                builder: (_, subLang, __) => _ControlPill(
                  label: '${subLang.flag} ${subLang.name}',
                  dotColor: AppTheme.accent,
                  onTap: () => _pickTargetLanguage(context, subLang.code),
                ),
              ),
              const Spacer(),
              _HeaderControlBtn(
                label: 'A-',
                tooltip: 'Smaller text',
                onTap: () => onFontSizeDelta(-3),
              ),
              const SizedBox(width: 4),
              _HeaderControlBtn(
                label: 'A+',
                tooltip: 'Larger text',
                onTap: () => onFontSizeDelta(3),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: blackoutMode ? 'Studio dark' : 'OLED pure black',
                child: GestureDetector(
                  onTap: onToggleBlackoutMode,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: blackoutMode
                          ? AppTheme.accent
                          : AppTheme.surface,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: blackoutMode
                            ? AppTheme.accent
                            : AppTheme.border,
                      ),
                    ),
                    child: Icon(
                      Icons.contrast_rounded,
                      size: 16,
                      color: blackoutMode
                          ? AppTheme.console
                          : AppTheme.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (state.status == ConversationStatus.error &&
            state.errorMessage != null)
          _ErrorBanner(message: state.errorMessage!),
        if (state.isSessionActive && !state.isConnected)
          const _ReconnectBanner(),
        Expanded(
          child: state.messages.isEmpty && state.partialTranscript.isEmpty
              ? _ListenEmptyState(
                  status: state.status,
                  isSessionActive: state.isSessionActive,
                  micLevelListenable: micLevelListenable,
                  onStart: onStart,
                )
              : ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(22, 22, 22, 24),
                  children: [
                    ...state.messages.map((msg) => Padding(
                          padding: const EdgeInsets.only(bottom: 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (msg.fromLanguage.isNotEmpty &&
                                  !msg.fromLanguage
                                      .toLowerCase()
                                      .contains('detected') &&
                                  msg.fromLanguage != 'auto-detect') ...[
                                Text(
                                  'FROM ${msg.fromLanguage.toUpperCase()}',
                                  style: const TextStyle(
                                    color: AppTheme.accent,
                                    fontSize: 10,
                                    letterSpacing: 1.0,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                              ],
                              if (msg.originalText.isNotEmpty) ...[
                                Text(
                                  msg.originalText,
                                  style: TextStyle(
                                    fontSize:
                                        (fontSize * 0.48).clamp(12.5, 17.0),
                                    color: AppTheme.textMuted,
                                    fontStyle: FontStyle.italic,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 5),
                              ],
                              Text(
                                msg.translatedText,
                                style: TextStyle(
                                  fontSize: fontSize,
                                  fontWeight: FontWeight.w400,
                                  height: 1.32,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        )),
                    if (state.partialTranscript.isNotEmpty)
                      Text(
                        state.partialTranscript,
                        style: TextStyle(
                          fontSize: (fontSize - 2).clamp(18.0, 40.0),
                          fontWeight: FontWeight.w300,
                          height: 1.32,
                          color: AppTheme.textSecondary.withValues(alpha: 0.65),
                          fontStyle: FontStyle.italic,
                        ),
                      )
                          .animate(onPlay: (c) => c.repeat(reverse: true))
                          .fade(begin: 0.4, end: 1.0, duration: 650.ms),
                  ],
                ),
        ),
        _StatusBar(
          status: state.status,
          isSessionActive: state.isSessionActive,
          isMutedListenable: isMutedListenable,
          micLevelListenable: micLevelListenable,
          onToggleMute: onToggleMute,
          onToggleTest: null,
          showTestInput: false,
        ),
      ],
    );
  }
}

class _HeaderControlBtn extends StatelessWidget {
  const _HeaderControlBtn({
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: AppTheme.border),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: const TextStyle(
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 11.5,
            ),
          ),
        ),
      ),
    );
  }
}

// ── History tab ────────────────────────────────────────────────────────────────

class _HistoryTab extends ConsumerStatefulWidget {
  const _HistoryTab();

  @override
  ConsumerState<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends ConsumerState<_HistoryTab> {
  String _query = '';

  void _openSession(ConversationSession session) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        side: BorderSide(color: AppTheme.border),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.74,
          minChildSize: 0.4,
          maxChildSize: 0.92,
          expand: false,
          builder: (_, scrollCtrl) => Column(
            children: [
              Container(
                margin: const EdgeInsets.only(top: 10, bottom: 8),
                width: 34,
                height: 3.5,
                decoration: BoxDecoration(
                  color: AppTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            session.title,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            DateFormat('MMM d, y · h:mm a')
                                .format(session.startedAt),
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.textMuted,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy transcript',
                      icon: const Icon(Icons.copy_rounded,
                          size: 19, color: AppTheme.textSecondary),
                      onPressed: () {
                        final text = session.messages.map((m) {
                          final orig = m.originalText.isNotEmpty
                              ? '${m.originalText}\n'
                              : '';
                          return '[${m.fromLanguage} → ${m.toLanguage}]\n$orig${m.translatedText}';
                        }).join('\n\n');
                        Clipboard.setData(ClipboardData(text: text));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Transcript copied to clipboard'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                    ),
                    IconButton(
                      tooltip: 'Delete session',
                      icon: const Icon(Icons.delete_outline_rounded,
                          size: 20, color: AppTheme.redEnd),
                      onPressed: () {
                        ref
                            .read(sessionHistoryProvider.notifier)
                            .deleteSession(session.id);
                        Navigator.of(ctx).pop();
                      },
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppTheme.border),
              Expanded(
                child: ListView.builder(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  itemCount: session.messages.length,
                  itemBuilder: (_, i) => TranslationBubble(
                    message: session.messages[i],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmClearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear history?'),
        content: const Text(
          'This removes all saved conversation transcripts from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel',
                style: TextStyle(color: AppTheme.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear',
                style: TextStyle(color: AppTheme.redEnd)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(sessionHistoryProvider.notifier).clearAll();
    }
  }

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(sessionHistoryProvider);
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? sessions
        : sessions.where((s) {
            if (s.title.toLowerCase().contains(q)) return true;
            return s.messages.any((m) =>
                m.originalText.toLowerCase().contains(q) ||
                m.translatedText.toLowerCase().contains(q));
          }).toList();

    if (sessions.isEmpty) {
      return const _PlaceholderTab(
        icon: Icons.history_rounded,
        label: 'No saved sessions yet',
      );
    }

    return Column(
      children: [
        Container(
          decoration: const BoxDecoration(
            color: AppTheme.console,
            border: Border(bottom: BorderSide(color: AppTheme.border)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 4, 10, 12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  style: const TextStyle(
                      color: AppTheme.textPrimary, fontSize: 13.5),
                  decoration: const InputDecoration(
                    hintText: 'Filter sessions…',
                    prefixIcon: Icon(Icons.search_rounded, size: 19),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 9),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              const SizedBox(width: 6),
              TextButton(
                onPressed: _confirmClearAll,
                child: const Text(
                  'CLEAR',
                  style: TextStyle(
                    color: AppTheme.redEnd,
                    fontSize: 11,
                    letterSpacing: 1.0,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const _PlaceholderTab(
                  icon: Icons.search_off_rounded,
                  label: 'No matching sessions',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
                  itemCount: filtered.length,
                  itemBuilder: (_, i) {
                    final s = filtered[i];
                    final preview = s.messages.isNotEmpty
                        ? s.messages.first.translatedText
                        : '';
                    final count = s.messages.length;
                    final isSub = s.mode == AppMode.subtitles;
                    final stripColor = isSub ? AppTheme.cyan : AppTheme.accent;

                    return GestureDetector(
                      onTap: () => _openSession(s),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            decoration: BoxDecoration(
                              color: AppTheme.surface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppTheme.border),
                            ),
                            child: IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Container(width: 3, color: stripColor),
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.all(13),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  s.title,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 14,
                                                    color: AppTheme.textPrimary,
                                                  ),
                                                ),
                                              ),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: stripColor
                                                      .withValues(alpha: 0.14),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  isSub
                                                      ? 'SUBTITLES'
                                                      : 'TRANSLATE',
                                                  style: TextStyle(
                                                    fontSize: 9.5,
                                                    letterSpacing: 0.7,
                                                    fontWeight: FontWeight.w700,
                                                    color: stripColor,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          if (preview.isNotEmpty) ...[
                                            const SizedBox(height: 6),
                                            Text(
                                              preview,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                color: AppTheme.textSecondary,
                                                height: 1.35,
                                              ),
                                            ),
                                          ],
                                          const SizedBox(height: 8),
                                          Row(
                                            children: [
                                              Text(
                                                DateFormat('MMM d · h:mm a')
                                                    .format(s.startedAt),
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: AppTheme.textMuted,
                                                  fontFeatures: [
                                                    FontFeature.tabularFigures()
                                                  ],
                                                ),
                                              ),
                                              const Spacer(),
                                              Text(
                                                '$count clip${count == 1 ? '' : 's'}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: AppTheme.textMuted,
                                                  fontFeatures: [
                                                    FontFeature.tabularFigures()
                                                  ],
                                                ),
                                              ),
                                            ],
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
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

// ── Discover tab (Interactive Travel Phrasebook) ───────────────────────────────

class _PhraseCategory {
  const _PhraseCategory({
    required this.name,
    required this.icon,
    required this.phrases,
  });

  final String name;
  final IconData icon;
  final List<String> phrases;
}

const List<_PhraseCategory> _kPhraseCategories = [
  _PhraseCategory(
    name: 'Greetings',
    icon: Icons.waving_hand_rounded,
    phrases: [
      'Hello, nice to meet you!',
      'Excuse me, do you speak English?',
      'Thank you very much!',
      'I\'m sorry, could you speak a little more slowly?',
      'Have a wonderful day!',
    ],
  ),
  _PhraseCategory(
    name: 'Dining',
    icon: Icons.restaurant_rounded,
    phrases: [
      'A table for two, please.',
      'Could we see the menu, please?',
      'What do you recommend?',
      'I have a food allergy — does this contain nuts?',
      'Could we have the check, please?',
    ],
  ),
  _PhraseCategory(
    name: 'Directions',
    icon: Icons.directions_rounded,
    phrases: [
      'Where is the nearest train station?',
      'How do I get to this address?',
      'Is it within walking distance?',
      'Could you call a taxi for me?',
      'Where is the restroom?',
    ],
  ),
  _PhraseCategory(
    name: 'Essentials',
    icon: Icons.medical_services_outlined,
    phrases: [
      'How much does this cost?',
      'Do you accept credit cards?',
      'Could you help me, please?',
      'Where is the nearest pharmacy?',
      'I need a doctor, please.',
    ],
  ),
];

class _DiscoverTab extends StatefulWidget {
  const _DiscoverTab({required this.onSpeakPhrase});

  final Future<void> Function(String phrase) onSpeakPhrase;

  @override
  State<_DiscoverTab> createState() => _DiscoverTabState();
}

class _DiscoverTabState extends State<_DiscoverTab> {
  int _selectedCategory = 0;
  final _chipScrollController = ScrollController();
  bool _showLeftFade = false;
  bool _showRightFade = false;

  @override
  void initState() {
    super.initState();
    _chipScrollController.addListener(_updateFades);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateFades());
  }

  @override
  void dispose() {
    _chipScrollController
      ..removeListener(_updateFades)
      ..dispose();
    super.dispose();
  }

  void _updateFades() {
    if (!_chipScrollController.hasClients) return;
    final pos = _chipScrollController.position;
    final left = pos.pixels > 2;
    final right = pos.maxScrollExtent - pos.pixels > 2;
    if (left != _showLeftFade || right != _showRightFade) {
      setState(() {
        _showLeftFade = left;
        _showRightFade = right;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final category = _kPhraseCategories[_selectedCategory];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Header console ────────────────────────────────────────────────
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            color: AppTheme.console,
            border: Border(bottom: BorderSide(color: AppTheme.border)),
          ),
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'TAP A PHRASE TO TRANSLATE & SPEAK',
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 10,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) {
                  _updateFades();
                  return false;
                },
                child: Stack(
                  children: [
                    SingleChildScrollView(
                      controller: _chipScrollController,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: List.generate(_kPhraseCategories.length, (i) {
                          final cat = _kPhraseCategories[i];
                          final selected = i == _selectedCategory;
                          return Padding(
                            padding: EdgeInsets.only(
                              right: i == _kPhraseCategories.length - 1 ? 0 : 8,
                            ),
                            child: GestureDetector(
                              onTap: () =>
                                  setState(() => _selectedCategory = i),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 13, vertical: 7),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? AppTheme.accent
                                      : AppTheme.surface,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: selected
                                        ? AppTheme.accent
                                        : AppTheme.border,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      cat.icon,
                                      size: 14,
                                      color: selected
                                          ? AppTheme.console
                                          : AppTheme.textSecondary,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      cat.name,
                                      style: TextStyle(
                                        color: selected
                                            ? AppTheme.console
                                            : AppTheme.textPrimary,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                    // Left edge scroll fade
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: 32,
                      child: IgnorePointer(
                        child: AnimatedOpacity(
                          opacity: _showLeftFade ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 150),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                colors: [
                                  AppTheme.console,
                                  AppTheme.console.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Right edge scroll fade
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      width: 40,
                      child: IgnorePointer(
                        child: AnimatedOpacity(
                          opacity: _showRightFade ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 150),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.centerRight,
                                end: Alignment.centerLeft,
                                colors: [
                                  AppTheme.console,
                                  AppTheme.console.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // ── Phrase clips list ─────────────────────────────────────────────
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
            itemCount: category.phrases.length,
            itemBuilder: (_, i) {
              final phrase = category.phrases[i];
              return GestureDetector(
                onTap: () => widget.onSpeakPhrase(phrase),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              width: 3,
                              color: AppTheme.accent.withValues(alpha: 0.7),
                            ),
                            Expanded(
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 13, 12, 13),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        phrase,
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w500,
                                          color: AppTheme.textPrimary,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Container(
                                      width: 32,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        color: AppTheme.surfaceRaised,
                                        borderRadius: BorderRadius.circular(7),
                                        border:
                                            Border.all(color: AppTheme.border),
                                      ),
                                      child: const Icon(
                                        Icons.play_arrow_rounded,
                                        size: 18,
                                        color: AppTheme.accent,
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
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ── Placeholder empty state ────────────────────────────────────────────────────

class _PlaceholderTab extends StatelessWidget {
  const _PlaceholderTab({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 42, color: AppTheme.border),
          const SizedBox(height: 12),
          Text(
            label,
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 14),
          ),
        ],
      ),
    );
  }
}
