import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../controllers/conversation_controller.dart';
import '../models/conversation_models.dart';
import '../services/voice_service.dart';
import '../theme/app_theme.dart';
import '../widgets/language_selector.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late String _myLangCode;
  late String _voiceId;

  // Custom voice fetch state
  final _voiceService = VoiceService();
  List<GrokVoice> _customVoices = [];
  bool _loadingVoices = false;
  String? _voiceLoadError;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(preferencesServiceProvider);
    _myLangCode = prefs.getMyLanguageCode();
    _voiceId = prefs.getVoiceId();
    _loadCustomVoices();
  }

  Future<void> _loadCustomVoices() async {
    if (!mounted) return;
    setState(() {
      _loadingVoices = true;
      _voiceLoadError = null;
    });
    try {
      final voices = await _voiceService.fetchCustomVoices();
      if (mounted) {
        setState(() {
          _customVoices = voices;
          _loadingVoices = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _voiceLoadError = 'Could not load cloned voices. Tap refresh to retry.';
          _loadingVoices = false;
        });
      }
    }
  }

  Future<void> _setMyLanguage(String code) async {
    final lang = kSupportedLanguages.firstWhere((l) => l.code == code);
    await ref
        .read(conversationControllerProvider.notifier)
        .setMyLanguage(code, lang.name);
    if (mounted) setState(() => _myLangCode = code);
  }

  Future<void> _selectVoice(String id) async {
    await ref.read(conversationControllerProvider.notifier).setVoiceId(id);
    if (mounted) setState(() => _voiceId = id);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(conversationControllerProvider);
    final controller = ref.read(conversationControllerProvider.notifier);
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: AppTheme.cream,
      appBar: AppBar(
        backgroundColor: AppTheme.dark,
        foregroundColor: Colors.white,
        title: const Text(
          'Settings',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          // ── My Language ────────────────────────────────────────────────────
          const _SectionHeader('Language'),
          _SettingsCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LanguageSelector(
                    label: 'My Language',
                    selectedCode: _myLangCode,
                    showAuto: false,
                    onChanged: _setMyLanguage,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Your primary language. Used as the default source '
                    'language in auto-detect mode.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: const Color(0xFF777777)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),

          // ── Voice ──────────────────────────────────────────────────────────
          const _SectionHeader('Translation Voice'),
          _SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: Row(
                    children: [
                      const Text(
                        'BUILT-IN VOICES',
                        style: TextStyle(
                          color: AppTheme.magenta,
                          fontSize: 11,
                          letterSpacing: 0.9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      if (state.isSessionActive)
                        const Text(
                          'Applies live',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF888888),
                          ),
                        ),
                    ],
                  ),
                ),
                ...kBuiltInVoices.map((v) => _VoiceTile(
                      voice: v,
                      selected: _voiceId == v.id,
                      onTap: () => _selectVoice(v.id),
                    )),

                // ── My Cloned Voices ──────────────────────────────────────
                const Divider(height: 1, color: Color(0xFFF0EBE3)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'MY CLONED VOICES',
                          style: TextStyle(
                            color: AppTheme.magenta,
                            fontSize: 11,
                            letterSpacing: 0.9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (!_loadingVoices)
                        IconButton(
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          tooltip: 'Refresh',
                          onPressed: _loadCustomVoices,
                          padding: EdgeInsets.zero,
                          color: const Color(0xFF777777),
                        ),
                    ],
                  ),
                ),
                if (_loadingVoices)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppTheme.magenta,
                        ),
                      ),
                    ),
                  )
                else if (_voiceLoadError != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                    child: Text(
                      _voiceLoadError!,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: AppTheme.errorColor),
                    ),
                  )
                else if (_customVoices.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'No cloned voices yet.',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: const Color(0xFF777777)),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Record ~90 s at console.x.ai → Voice Library → Clone Voice. '
                          'Tap ↺ above after creating one to load it here.\n'
                          'US only (excluding Illinois).',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: const Color(0xFF999999)),
                        ),
                      ],
                    ),
                  )
                else ...[
                  ..._customVoices.map((v) => _VoiceTile(
                        voice: v,
                        selected: _voiceId == v.id,
                        onTap: () => _selectVoice(v.id),
                      )),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                    child: Text(
                      'Tap ↺ to refresh after adding new voices in the xAI console.',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: const Color(0xFF999999)),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),

          // ── Display ────────────────────────────────────────────────────────
          const _SectionHeader('Display'),
          _SettingsCard(
            child: SwitchListTile(
              secondary: const Icon(Icons.closed_caption_outlined,
                  color: AppTheme.magenta),
              activeColor: AppTheme.magenta,
              title: const Text('Live subtitles',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'On Translate: show text while listening. Off: audio only.',
                style: TextStyle(color: Color(0xFF777777), fontSize: 13),
              ),
              value: state.subtitlesEnabled,
              onChanged: (_) => controller.toggleSubtitles(),
            ),
          ),
          const SizedBox(height: 18),

          // ── VAD settings ───────────────────────────────────────────────────
          const _SectionHeader('Voice Detection (VAD)'),
          _SettingsCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Sensitivity threshold',
                          style: TextStyle(
                              fontWeight: FontWeight.w500, fontSize: 14)),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.magenta.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          state.vadThreshold.toStringAsFixed(2),
                          style: const TextStyle(
                            color: AppTheme.magenta,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: AppTheme.magenta,
                      thumbColor: AppTheme.magenta,
                      inactiveTrackColor:
                          AppTheme.magenta.withValues(alpha: 0.2),
                    ),
                    child: Slider(
                      value: state.vadThreshold,
                      min: 0.3,
                      max: 0.9,
                      divisions: 12,
                      label: state.vadThreshold.toStringAsFixed(2),
                      onChanged: controller.setVadThreshold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Lower = more sensitive to quiet speech. Default: 0.70. '
                    'Changes apply immediately during an active session.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: const Color(0xFF777777)),
                  ),
                  const Divider(height: 24, color: Color(0xFFF0EBE3)),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Silence duration (ms)',
                          style: TextStyle(
                              fontWeight: FontWeight.w500, fontSize: 14)),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.magenta.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${state.vadSilenceDurationMs} ms',
                          style: const TextStyle(
                            color: AppTheme.magenta,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: AppTheme.magenta,
                      thumbColor: AppTheme.magenta,
                      inactiveTrackColor:
                          AppTheme.magenta.withValues(alpha: 0.2),
                    ),
                    child: Slider(
                      value: state.vadSilenceDurationMs.toDouble(),
                      min: 200,
                      max: 800,
                      divisions: 12,
                      label: '${state.vadSilenceDurationMs} ms',
                      onChanged: (v) =>
                          controller.setVadSilenceDuration(v.round()),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Time after speech stops before translation triggers. '
                    'Default: 300 ms. Changes apply immediately during an active session.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: const Color(0xFF777777)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),

          // ── About ──────────────────────────────────────────────────────────
          const _SectionHeader('About'),
          _SettingsCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _InfoRow('App', 'Babelfish v1.0.0'),
                  const _InfoRow('API endpoint', 'wss://api.x.ai/v1/realtime'),
                  const _InfoRow('Audio format', 'PCM16 · 16 kHz · Mono'),
                  const _InfoRow('VAD mode', 'server_vad'),
                  const _InfoRow('Auth', 'Server-side proxy (no key on device)'),
                  const SizedBox(height: 12),
                  Text(
                    'Echo cancellation uses browser/device AEC plus playback gating. '
                    'Bluetooth per-earbud routing is out of scope.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: const Color(0xFF888888)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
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
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 4),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          color: AppTheme.magenta,
          fontSize: 11,
          letterSpacing: 1.2,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _VoiceTile extends StatelessWidget {
  const _VoiceTile({
    required this.voice,
    required this.selected,
    required this.onTap,
  });
  final GrokVoice voice;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        color: selected
            ? AppTheme.magenta.withValues(alpha: 0.06)
            : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            if (voice.isCustom)
              Container(
                margin: const EdgeInsets.only(right: 10),
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.magenta.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'CLONE',
                  style: TextStyle(
                    color: AppTheme.magenta,
                    fontWeight: FontWeight.w700,
                    fontSize: 9,
                    letterSpacing: 0.6,
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Icon(
                  Icons.record_voice_over_outlined,
                  size: 18,
                  color: selected
                      ? AppTheme.magenta
                      : const Color(0xFF888888),
                ),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    voice.name,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight:
                          selected ? FontWeight.w700 : FontWeight.w500,
                      color: AppTheme.dark,
                    ),
                  ),
                  Text(
                    voice.description,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: const Color(0xFF777777)),
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_circle_rounded,
                  size: 20, color: AppTheme.magenta)
            else
              const SizedBox(width: 20),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 115,
            child: Text(
              label,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: const Color(0xFF888888)),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: AppTheme.dark),
            ),
          ),
        ],
      ),
    );
  }
}
