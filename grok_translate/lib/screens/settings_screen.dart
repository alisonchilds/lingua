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
    } catch (_) {
      if (mounted) {
        setState(() {
          _voiceLoadError =
              'Could not load cloned voices. Tap refresh to retry.';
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

    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        backgroundColor: AppTheme.console,
        foregroundColor: AppTheme.textPrimary,
        title: const Text(
          'PREFERENCES',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
            letterSpacing: 1.4,
          ),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppTheme.border),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 36),
        children: [
          // ── Language ───────────────────────────────────────────────────────
          const _SectionHeader('Language'),
          _SettingsPanel(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LanguageSelector(
                    label: 'Primary Language',
                    selectedCode: _myLangCode,
                    showAuto: false,
                    onChanged: _setMyLanguage,
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Default source language for Translate auto-detect mode.',
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // ── Voice ──────────────────────────────────────────────────────────
          const _SectionHeader('Voice Engine'),
          _SettingsPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                  child: Row(
                    children: [
                      const Text(
                        'BUILT-IN VOICES',
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 10,
                          letterSpacing: 1.0,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      if (state.isSessionActive)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.meterGreen.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'LIVE',
                            style: TextStyle(
                              fontSize: 9,
                              letterSpacing: 0.8,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.meterGreen,
                            ),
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
                const Divider(height: 1, color: AppTheme.borderSubtle),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'CLONED VOICES',
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 10,
                            letterSpacing: 1.0,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (!_loadingVoices)
                        IconButton(
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          tooltip: 'Refresh',
                          onPressed: _loadCustomVoices,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                              minWidth: 32, minHeight: 32),
                          color: AppTheme.textSecondary,
                        ),
                    ],
                  ),
                ),
                if (_loadingVoices)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppTheme.accent,
                        ),
                      ),
                    ),
                  )
                else if (_voiceLoadError != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                    child: Text(
                      _voiceLoadError!,
                      style: const TextStyle(
                          color: AppTheme.errorColor, fontSize: 12),
                    ),
                  )
                else if (_customVoices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(14, 2, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'No cloned voices found.',
                          style: TextStyle(
                              color: AppTheme.textSecondary, fontSize: 13),
                        ),
                        SizedBox(height: 5),
                        Text(
                          'Record ~90 s at console.x.ai → Voice Library → Clone Voice, then tap refresh above.',
                          style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 12,
                              height: 1.4),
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
                  const Padding(
                    padding: EdgeInsets.fromLTRB(14, 6, 14, 12),
                    child: Text(
                      'Tap refresh after adding new voices in the xAI console.',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),

          // ── Display ────────────────────────────────────────────────────────
          const _SectionHeader('Display'),
          _SettingsPanel(
            child: SwitchListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              secondary: const Icon(Icons.closed_caption_outlined,
                  color: AppTheme.accent, size: 20),
              title: const Text(
                'Live transcripts',
                style: TextStyle(
                  color: AppTheme.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              subtitle: const Text(
                'Show text cards while listening. Disable for audio only.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
              value: state.subtitlesEnabled,
              onChanged: (_) => controller.toggleSubtitles(),
            ),
          ),
          const SizedBox(height: 20),

          // ── Voice Detection (VAD) ──────────────────────────────────────────
          const _SectionHeader('Voice Detection (VAD)'),
          _SettingsPanel(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Sensitivity threshold',
                        style: TextStyle(
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w500,
                          fontSize: 13,
                        ),
                      ),
                      _ValueReadout(state.vadThreshold.toStringAsFixed(2)),
                    ],
                  ),
                  Slider(
                    value: state.vadThreshold,
                    min: 0.3,
                    max: 0.9,
                    divisions: 12,
                    label: state.vadThreshold.toStringAsFixed(2),
                    onChanged: controller.setVadThreshold,
                  ),
                  const Text(
                    'Lower catches quieter speech. Default: 0.70. Applies live.',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                  ),
                  const Divider(height: 24, color: AppTheme.borderSubtle),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Silence gate',
                        style: TextStyle(
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w500,
                          fontSize: 13,
                        ),
                      ),
                      _ValueReadout('${state.vadSilenceDurationMs} ms'),
                    ],
                  ),
                  Slider(
                    value: state.vadSilenceDurationMs.toDouble(),
                    min: 200,
                    max: 800,
                    divisions: 12,
                    label: '${state.vadSilenceDurationMs} ms',
                    onChanged: (v) =>
                        controller.setVadSilenceDuration(v.round()),
                  ),
                  const Text(
                    'Pause length before translation fires. Default: 300 ms. Applies live.',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // ── Engine Info ────────────────────────────────────────────────────
          const _SectionHeader('Audio Engine'),
          const _SettingsPanel(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _InfoRow('Build', 'Babelfish v1.0.0'),
                  _InfoRow('Endpoint', 'wss://api.x.ai/v1/realtime'),
                  _InfoRow('Format', 'PCM16 · 16 kHz · Mono'),
                  _InfoRow('VAD', 'server_vad'),
                  _InfoRow('Auth', 'Cloudflare Worker proxy'),
                  SizedBox(height: 10),
                  Text(
                    'Echo cancellation uses device/browser AEC plus playback gating.',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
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

class _SettingsPanel extends StatelessWidget {
  const _SettingsPanel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.border),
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
      padding: const EdgeInsets.only(bottom: 8, left: 2),
      child: Row(
        children: [
          Container(
            width: 5,
            height: 5,
            margin: const EdgeInsets.only(right: 7),
            decoration: const BoxDecoration(
              color: AppTheme.accent,
              shape: BoxShape.circle,
            ),
          ),
          Text(
            title.toUpperCase(),
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 10.5,
              letterSpacing: 1.3,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ValueReadout extends StatelessWidget {
  const _ValueReadout(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppTheme.surfaceRaised,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: AppTheme.border),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: AppTheme.accent,
          fontWeight: FontWeight.w700,
          fontSize: 11.5,
          fontFeatures: [FontFeature.tabularFigures()],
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
    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.accent.withValues(alpha: 0.08)
              : Colors.transparent,
          border: Border(
            left: BorderSide(
              color: selected ? AppTheme.accent : Colors.transparent,
              width: 2.5,
            ),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            if (voice.isCustom)
              Container(
                margin: const EdgeInsets.only(right: 10),
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'CLONE',
                  style: TextStyle(
                    color: AppTheme.accent,
                    fontWeight: FontWeight.w700,
                    fontSize: 9,
                    letterSpacing: 0.7,
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Icon(
                  Icons.graphic_eq_rounded,
                  size: 16,
                  color: selected ? AppTheme.accent : AppTheme.textMuted,
                ),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    voice.name,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  Text(
                    voice.description,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_rounded, size: 18, color: AppTheme.accent)
            else
              const SizedBox(width: 18),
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label.toUpperCase(),
              style: const TextStyle(
                color: AppTheme.textMuted,
                fontSize: 10.5,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 12.5,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
