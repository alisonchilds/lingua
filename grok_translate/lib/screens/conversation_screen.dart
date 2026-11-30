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

  // Test input
  final _testInputController = TextEditingController();
  bool _showTestInput = false;

  @override
  void initState() {
    super.initState();
    // Session starts only when the user taps the Listen circle — not automatically.
  }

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
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _endSession() async {
    await ref.read(conversationControllerProvider.notifier).endSession();
    // Return to the idle circle — user taps it again to restart.
  }

  /// Called when the user taps a bottom-nav tab.
  /// Ends any active session and switches the app mode to match the new tab.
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
    });

    return Scaffold(
      backgroundColor: AppTheme.cream,
      appBar: _BabelfishAppBar(
        state: state,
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
            showTestInput: _showTestInput,
            testInputController: _testInputController,
            onToggleTest: () => setState(() => _showTestInput = !_showTestInput),
            onSubmitTest: _submitTestInput,
            onStart: _startSession,
            isMutedListenable: controller.isMutedNotifier,
            onToggleMute: controller.toggleMute,
            hasAudio: controller.hasAudio,
            onReplay: controller.replayMessage,
          ),
          // ── Tab 1: Subtitles ──────────────────────────────────────────────
          _SubtitlesTab(
            state: state,
            scrollController: _subtitlesScrollController,
            onStart: _startSession,
            isMutedListenable: controller.isMutedNotifier,
            onToggleMute: controller.toggleMute,
          ),
          // ── Tab 2: History ────────────────────────────────────────────────
          const _HistoryTab(),
          // ── Tab 3: Discover ───────────────────────────────────────────────
          const _PlaceholderTab(
            icon: Icons.language_rounded,
            label: 'Discover coming soon',
          ),
        ],
      ),
      bottomNavigationBar: _BabelfishBottomNav(
        currentIndex: _currentTab,
        onTap: _onTabChanged,
      ),
    );
  }
}

// ── App bar ────────────────────────────────────────────────────────────────────

class _BabelfishAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _BabelfishAppBar({
    required this.state,
    required this.onSettings,
    this.onEnd,
  });
  final ConversationState state;
  final VoidCallback onSettings;
  final VoidCallback? onEnd;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      backgroundColor: AppTheme.dark,
      leading: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Fish logo
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppTheme.magenta,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Center(
                child: Text('🐟', style: TextStyle(fontSize: 16)),
              ),
            ),
            const SizedBox(width: 8),
            const Text(
              'Babelfish',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 18,
              ),
            ),
          ],
        ),
      ),
      leadingWidth: 160,
      actions: [
        if (onEnd != null)
          IconButton(
            onPressed: onEnd,
            tooltip: 'End session',
            icon: const Icon(Icons.stop_circle_rounded),
            color: AppTheme.redEnd,
            iconSize: 28,
          ),
        IconButton(
          icon: const Icon(Icons.settings_outlined, color: Colors.white),
          onPressed: onSettings,
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}

// ── Translate tab ──────────────────────────────────────────────────────────────

class _TranslateTab extends StatelessWidget {
  const _TranslateTab({
    required this.state,
    required this.scrollController,
    required this.showTestInput,
    required this.testInputController,
    required this.onToggleTest,
    required this.onSubmitTest,
    required this.onStart,
    required this.isMutedListenable,
    required this.onToggleMute,
    required this.hasAudio,
    required this.onReplay,
  });

  final ConversationState state;
  final ScrollController scrollController;
  final bool showTestInput;
  final TextEditingController testInputController;
  final VoidCallback? onToggleTest;
  final VoidCallback onSubmitTest;
  final VoidCallback onStart;
  final ValueListenable<bool> isMutedListenable;
  final VoidCallback onToggleMute;
  final bool Function(String id) hasAudio;
  final void Function(String id) onReplay;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // ── Language pill selector ─────────────────────────────────────────
        _LanguagePills(state: state),

        // ── Error banner ───────────────────────────────────────────────────
        if (state.status == ConversationStatus.error &&
            state.errorMessage != null)
          _ErrorBanner(message: state.errorMessage!),

        if (state.isSessionActive && !state.isConnected)
          const _ReconnectBanner(),

        Expanded(
          child: state.messages.isEmpty &&
                  (!_showLiveText(state) || state.partialTranscript.isEmpty)
              ? _ListenEmptyState(
                  status: state.status,
                  isSessionActive: state.isSessionActive,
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
          onToggleMute: onToggleMute,
          onToggleTest: kDebugMode ? onToggleTest : null,
          showTestInput: showTestInput,
        ),
      ],
    );
  }

  static bool _showLiveText(ConversationState state) => state.subtitlesEnabled;
}

// ── Language pills ─────────────────────────────────────────────────────────────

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
          // Also persist as myLanguage when the user updates the left pill
          if (isLeft && lang.code != 'auto') {
            ref.read(preferencesServiceProvider).setMyLanguage(lang.code, lang.name);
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
    ref.read(conversationControllerProvider.notifier).setLanguageConfig(swapped);
    ref
        .read(preferencesServiceProvider)
        .setMyLanguage(swapped.lang1Code, swapped.lang1Name);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = state.languageConfig ?? const LanguageConfig();

    final myLang = ref.read(preferencesServiceProvider).getMyLanguageName();
    final lang1 = cfg.lang1Name == 'Auto Detect' ? myLang : cfg.lang1Name;
    // Only show detectedLang2 in auto-detect mode; explicit picks always win.
    final lang2 = cfg.autoDetect
        ? (state.detectedLang2 ?? 'Auto')
        : cfg.lang2Name;
    final canSwap =
        !cfg.autoDetect && cfg.lang1Code != 'auto' && cfg.lang2Code != 'auto';

    return Container(
      color: AppTheme.dark,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _Pill(
            label: lang1,
            onTap: () => _pick(context, ref, isLeft: true),
          ),
          GestureDetector(
            onTap: canSwap ? () => _swap(ref) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Icon(
                Icons.swap_horiz_rounded,
                color: Colors.white.withValues(alpha: canSwap ? 0.85 : 0.4),
                size: 20,
              ),
            ),
          ),
          _Pill(
            label: lang2,
            onTap: () => _pick(context, ref, isLeft: false),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF2C2C2E),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.keyboard_arrow_down_rounded,
                color: Colors.white54, size: 16),
          ],
        ),
      ),
    );
  }
}

// ── Language picker sheet ──────────────────────────────────────────────────────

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
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle
          Container(
            margin: const EdgeInsets.only(top: 12, bottom: 8),
            width: 36,
            height: 4,
            decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2)),
          ),
          // Title
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Text(widget.title,
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w700)),
          ),
          // Search field
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'Search language…',
                prefixIcon: const Icon(Icons.search, size: 20),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12)),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          const SizedBox(height: 8),
          // Language list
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
                  leading: Text(lang.flag,
                      style: const TextStyle(fontSize: 22)),
                  title: Text(lang.name,
                      style: TextStyle(
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w400)),
                  trailing: selected
                      ? const Icon(Icons.check_circle_rounded,
                          color: AppTheme.magenta)
                      : null,
                  onTap: () => widget.onSelect(lang),
                  dense: true,
                );
              },
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

// ── Empty "Listen" state ───────────────────────────────────────────────────────

class _ListenEmptyState extends StatelessWidget {
  const _ListenEmptyState({
    required this.status,
    required this.isSessionActive,
    required this.onStart,
  });
  final ConversationStatus status;
  final bool isSessionActive;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final isListening = status == ConversationStatus.listening;

    // The circle pulses only when actively listening
    Widget circle = Container(
      width: 130,
      height: 130,
      decoration: BoxDecoration(
        color: isSessionActive ? AppTheme.magenta : const Color(0xFFDDDDDD),
        shape: BoxShape.circle,
        boxShadow: isSessionActive
            ? [
                BoxShadow(
                  color: AppTheme.magenta.withValues(alpha: 0.35),
                  blurRadius: 24,
                  spreadRadius: 4,
                ),
              ]
            : [],
      ),
      child: Icon(
        isSessionActive ? Icons.graphic_eq_rounded : Icons.mic_none_rounded,
        color: Colors.white,
        size: 54,
      ),
    );

    if (isListening) {
      circle = circle
          .animate(onPlay: (c) => c.repeat(reverse: true))
          .scale(
            begin: const Offset(1, 1),
            end: const Offset(1.07, 1.07),
            duration: 900.ms,
            curve: Curves.easeInOut,
          );
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: isSessionActive ? null : onStart,
            child: circle,
          ),
          if (!isSessionActive) ...[
            const SizedBox(height: 22),
            const Text(
              'Tap to listen',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: Color(0xFF888888),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Tap the circle to start',
              style: TextStyle(fontSize: 14, color: Color(0xFFAAAAAA)),
            ),
          ],
        ],
      ),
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
  });

  final List<TranslationMessage> messages;
  final ScrollController scrollController;
  final String partialTranscript;
  final bool showTranslationText;
  final bool Function(String id) hasAudio;
  final void Function(String id) onReplay;

  @override
  Widget build(BuildContext context) {
    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.only(top: 12, bottom: 16),
      children: [
        ...messages.map((msg) => TranslationBubble(
              message: msg,
              showTranslationText: showTranslationText,
              onReplay: hasAudio(msg.id) ? () => onReplay(msg.id) : null,
            )),
        if (partialTranscript.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            child: Text(
              partialTranscript,
              style: TextStyle(
                fontSize: 14,
                fontStyle: FontStyle.italic,
                color: Colors.black.withValues(alpha: 0.4),
              ),
            ),
          ).animate(onPlay: (c) => c.repeat(reverse: true)).fade(
              begin: 0.4, end: 1.0, duration: 600.ms),
      ],
    );
  }
}

// ── Status + control bar ───────────────────────────────────────────────────────

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.status,
    required this.isSessionActive,
    required this.isMutedListenable,
    required this.onToggleMute,
    required this.onToggleTest,
    required this.showTestInput,
  });

  final ConversationStatus status;
  final bool isSessionActive;
  final ValueListenable<bool> isMutedListenable;
  final VoidCallback onToggleMute;
  final VoidCallback? onToggleTest;
  final bool showTestInput;

  String _statusLabel(bool isMuted) {
    if (isMuted) return 'Mic muted';
    return switch (status) {
      ConversationStatus.listening => 'Listening…',
      ConversationStatus.translating => 'Translating…',
      ConversationStatus.speaking => 'Speaking…',
      ConversationStatus.error => 'Error',
      _ => 'Starting…',
    };
  }

  @override
  Widget build(BuildContext context) {
    if (!isSessionActive) return const SizedBox.shrink();

    return ValueListenableBuilder<bool>(
      valueListenable: isMutedListenable,
      builder: (context, isMuted, _) {
        return Container(
          color: AppTheme.cream,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(
            children: [
              if (onToggleTest != null)
                GestureDetector(
                  onTap: onToggleTest,
                  child: Icon(
                    showTestInput
                        ? Icons.keyboard_hide_outlined
                        : Icons.keyboard_outlined,
                    size: 20,
                    color: showTestInput
                        ? AppTheme.magenta
                        : const Color(0xFFAAAAAA),
                  ),
                )
              else
                const SizedBox(width: 36),
              Expanded(
                child: Center(
                  child: Text(
                    _statusLabel(isMuted),
                    style: TextStyle(
                      color: isMuted
                          ? const Color(0xFF888888)
                          : status == ConversationStatus.error
                              ? AppTheme.errorColor
                              : AppTheme.magenta,
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
              Tooltip(
                message: isMuted ? 'Unmute microphone' : 'Mute microphone',
                child: GestureDetector(
                  onTap: onToggleMute,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: isMuted
                          ? AppTheme.redEnd.withValues(alpha: 0.14)
                          : Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isMuted
                            ? AppTheme.redEnd.withValues(alpha: 0.4)
                            : const Color(0xFFE0DAD0),
                      ),
                    ),
                    child: Icon(
                      isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                      size: 18,
                      color: isMuted ? AppTheme.redEnd : AppTheme.dark,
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

// ── Test input bar ─────────────────────────────────────────────────────────────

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
      decoration: BoxDecoration(
        color: AppTheme.magenta.withValues(alpha: 0.08),
        border: Border(
          top: BorderSide(color: AppTheme.magenta.withValues(alpha: 0.3)),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: AppTheme.magenta.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                  color: AppTheme.magenta.withValues(alpha: 0.4)),
            ),
            child: const Text('TEST',
                style: TextStyle(
                    color: AppTheme.magenta,
                    fontWeight: FontWeight.bold,
                    fontSize: 10,
                    letterSpacing: 0.8)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              enabled: isActive,
              decoration: const InputDecoration(
                hintText: 'Type text to translate…',
                isDense: true,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(20))),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(20))),
              ),
              style: const TextStyle(fontSize: 13),
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSubmit(),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.send_rounded),
            iconSize: 20,
            color: AppTheme.magenta,
            onPressed: isActive ? onSubmit : null,
          ),
        ],
      ),
    );
  }
}

// ── Error banner ───────────────────────────────────────────────────────────────

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: AppTheme.errorColor.withValues(alpha: 0.1),
      child: Text(
        message,
        style: const TextStyle(color: AppTheme.errorColor, fontSize: 13),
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
      color: AppTheme.magenta.withValues(alpha: 0.12),
      child: const Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppTheme.magenta,
            ),
          ),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Reconnecting to the translation server…',
              style: TextStyle(color: AppTheme.magenta, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Bottom navigation bar ──────────────────────────────────────────────────────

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
      color: AppTheme.dark,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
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
                icon: Icons.language_rounded,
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
    final color = selected ? Colors.white : Colors.white.withValues(alpha: 0.4);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(icon, color: Colors.white, size: 22),
              )
            else
              Icon(icon, color: color, size: 22),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight:
                    selected ? FontWeight.w600 : FontWeight.w400,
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
    required this.onStart,
    required this.isMutedListenable,
    required this.onToggleMute,
  });

  final ConversationState state;
  final ScrollController scrollController;
  final VoidCallback onStart;
  final ValueListenable<bool> isMutedListenable;
  final VoidCallback onToggleMute;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      children: [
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
                  onStart: onStart,
                )
              : ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                  children: [
                    ...state.messages.map((msg) => Padding(
                          padding: const EdgeInsets.only(bottom: 28),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (msg.fromLanguage.isNotEmpty &&
                                  !msg.fromLanguage
                                      .toLowerCase()
                                      .contains('detected') &&
                                  msg.fromLanguage != 'auto-detect') ...[
                                Text(
                                  'From ${msg.fromLanguage}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: const Color(0xFF999999),
                                    letterSpacing: 0.3,
                                  ),
                                ),
                                const SizedBox(height: 4),
                              ],
                              // Original text (small italic)
                              if (msg.originalText.isNotEmpty) ...[
                                Text(
                                  msg.originalText,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: Color(0xFF888888),
                                    fontStyle: FontStyle.italic,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 4),
                              ],
                              // Translation (large)
                              Text(
                                msg.translatedText,
                                style: const TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w300,
                                  height: 1.3,
                                  color: Color(0xFF1A1A1A),
                                ),
                              ),
                            ],
                          ),
                        )),
                    // Streaming partial
                    if (state.partialTranscript.isNotEmpty)
                      Text(
                        state.partialTranscript,
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w300,
                          height: 1.3,
                          color: const Color(0xFF1A1A1A).withValues(alpha: 0.35),
                          fontStyle: FontStyle.italic,
                        ),
                      )
                          .animate(onPlay: (c) => c.repeat(reverse: true))
                          .fade(begin: 0.4, end: 1.0, duration: 700.ms),
                  ],
                ),
        ),

        _StatusBar(
          status: state.status,
          isSessionActive: state.isSessionActive,
          isMutedListenable: isMutedListenable,
          onToggleMute: onToggleMute,
          onToggleTest: null,
          showTestInput: false,
        ),
      ],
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
      backgroundColor: AppTheme.cream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.4,
          maxChildSize: 0.92,
          expand: false,
          builder: (_, scrollCtrl) => Column(
            children: [
              Container(
                margin: const EdgeInsets.only(top: 10, bottom: 8),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[400],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            session.title,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.dark,
                            ),
                          ),
                          Text(
                            DateFormat('MMM d, y · h:mm a')
                                .format(session.startedAt),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF888888),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy transcript',
                      icon: const Icon(Icons.copy_rounded, size: 20),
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
              const Divider(height: 1),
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
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear', style: TextStyle(color: AppTheme.redEnd)),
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
        label: 'Saved conversations will appear here',
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'Search transcripts…',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    fillColor: Colors.white,
                    filled: true,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              const SizedBox(width: 6),
              TextButton(
                onPressed: _confirmClearAll,
                child: const Text(
                  'Clear',
                  style: TextStyle(color: AppTheme.redEnd, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const _PlaceholderTab(
                  icon: Icons.search_off_rounded,
                  label: 'No matching conversations',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                  itemCount: filtered.length,
                  itemBuilder: (_, i) {
                    final s = filtered[i];
                    final preview = s.messages.isNotEmpty
                        ? s.messages.first.translatedText
                        : '';
                    final count = s.messages.length;
                    return GestureDetector(
                      onTap: () => _openSession(s),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    s.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                      color: AppTheme.dark,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppTheme.magenta
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    s.mode == AppMode.subtitles
                                        ? 'Subtitles'
                                        : 'Translate',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.magenta,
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
                                  fontSize: 14,
                                  color: Color(0xFF444444),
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
                                    fontSize: 12,
                                    color: Color(0xFF888888),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '$count phrase${count == 1 ? '' : 's'}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF888888),
                                  ),
                                ),
                              ],
                            ),
                          ],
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

// ── Placeholder tabs ───────────────────────────────────────────────────────────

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
          Icon(icon, size: 48, color: const Color(0xFFCCCCCC)),
          const SizedBox(height: 12),
          Text(label,
              style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 16)),
        ],
      ),
    );
  }
}
