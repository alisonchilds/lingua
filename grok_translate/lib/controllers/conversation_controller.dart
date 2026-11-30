import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';
import 'package:uuid/uuid.dart';

import '../models/conversation_models.dart';
import '../models/grok_api_models.dart';
import '../models/session_history.dart';
import '../services/audio_player_service.dart';
import '../services/grok_api_service.dart';
import '../services/grok_audio_service.dart';
import '../services/preferences_service.dart';
import '../utils/transcript_correction.dart';
import '../utils/transcript_language_hint.dart';
import '../utils/translation_guard.dart';
import '../utils/translation_text_cleanup.dart';

// ---------------------------------------------------------------------------
// Providers
// ---------------------------------------------------------------------------

final preferencesServiceProvider = Provider<PreferencesService>((ref) {
  throw UnimplementedError('Override in ProviderScope');
});

final grokApiServiceProvider = Provider<GrokApiService>((ref) {
  final svc = GrokApiService();
  ref.onDispose(svc.dispose);
  return svc;
});

final grokAudioServiceProvider = Provider<GrokAudioService>((ref) {
  final svc = GrokAudioService();
  ref.onDispose(svc.dispose);
  return svc;
});

final audioPlayerServiceProvider = Provider<AudioPlayerService>((ref) {
  final svc = AudioPlayerService();
  ref.onDispose(svc.dispose);
  return svc;
});

/// Persisted list of completed conversation sessions (newest first).
class SessionHistoryNotifier extends StateNotifier<List<ConversationSession>> {
  SessionHistoryNotifier(this._prefs) : super(_prefs.getSessionHistory());

  final PreferencesService _prefs;

  Future<void> addSession(ConversationSession session) async {
    final updated = [session, ...state];
    state = updated;
    await _prefs.saveSessionHistory(updated);
  }

  Future<void> deleteSession(String id) async {
    final updated = state.where((s) => s.id != id).toList();
    state = updated;
    await _prefs.saveSessionHistory(updated);
  }

  Future<void> clearAll() async {
    state = const [];
    await _prefs.saveSessionHistory(const []);
  }
}

final sessionHistoryProvider =
    StateNotifierProvider<SessionHistoryNotifier, List<ConversationSession>>(
        (ref) {
  return SessionHistoryNotifier(ref.watch(preferencesServiceProvider));
});

/// Main conversation state provider.
final conversationControllerProvider =
    StateNotifierProvider<ConversationController, ConversationState>((ref) {
  return ConversationController(
    apiService: ref.watch(grokApiServiceProvider),
    audioService: ref.watch(grokAudioServiceProvider),
    playerService: ref.watch(audioPlayerServiceProvider),
    prefsService: ref.watch(preferencesServiceProvider),
    historyNotifier: ref.read(sessionHistoryProvider.notifier),
  );
});

// ---------------------------------------------------------------------------
// Controller
// ---------------------------------------------------------------------------

/// Orchestrates the full translation loop for both Translator and Subtitles
/// modes through a single persistent Realtime API WebSocket.
///
/// ── Unified architecture ──────────────────────────────────────────────────
///
///   Both modes use the same pipeline:
///     Mic → GrokApiService (Realtime WS) → VAD → Whisper transcript
///       → _triggerTranslation() → requestTranslation()
///         Translator: audio + text response → AudioPlayerService → speaker
///         Subtitles:  text-only response   → partialTranscript → messages
///
/// ── State machine ─────────────────────────────────────────────────────────
///   idle       → listening   (session started, VAD waiting for speech)
///   listening  → translating (transcript accumulator fires)
///   translating→ speaking    (first audio delta received — Translator only)
///   speaking   → listening   (audio.done + playback complete)
///   *          → error       (unrecoverable error)
class ConversationController extends StateNotifier<ConversationState> {
  ConversationController({
    required GrokApiService apiService,
    required GrokAudioService audioService,
    required AudioPlayerService playerService,
    required PreferencesService prefsService,
    required SessionHistoryNotifier historyNotifier,
  })  : _api = apiService,
        _audio = audioService,
        _player = playerService,
        _prefs = prefsService,
        _history = historyNotifier,
        super(const ConversationState()) {
    _init();
  }

  final GrokApiService _api;
  final GrokAudioService _audio;
  final AudioPlayerService _player;
  final PreferencesService _prefs;
  final SessionHistoryNotifier _history;
  final Logger _log = Logger(printer: PrettyPrinter(methodCount: 0));
  final _uuid = const Uuid();

  /// Reactive mute toggle for active sessions without tearing down the socket.
  final ValueNotifier<bool> isMutedNotifier = ValueNotifier<bool>(false);

  /// Reactive normalized microphone loudness (0.0 – 1.0) for visual meters.
  final ValueNotifier<double> micLevelNotifier = ValueNotifier<double>(0.0);

  /// ID of the message whose cached audio is currently being replayed, or null.
  final ValueNotifier<String?> replayingMessageIdNotifier =
      ValueNotifier<String?>(null);

  /// Target display language for Subtitles mode — kept independent from
  /// Translate mode's language pair so changing one never corrupts the other.
  late final ValueNotifier<SupportedLanguage> subtitleLanguageNotifier;

  DateTime? _sessionStartedAt;
  String? _pendingInitialPhrase;

  StreamSubscription? _apiEventSub;
  StreamSubscription? _micSub;
  StreamSubscription? _micLevelSub;
  StreamSubscription? _connectionSub;
  StreamSubscription? _playerSub;

  // Accumulate transcript deltas for the current utterance
  final StringBuffer _transcriptBuffer = StringBuffer();

  String? _pendingFrom;
  String? _pendingTo;
  String? _pendingPairLang1;
  String? _pendingPairLang2;
  Speaker? _pendingSpeaker;
  String? _pendingTranscript; // original spoken/typed text shown small in bubble
  String? _utteranceDetectedLang; // language detected for THIS utterance only
  bool _responseMessageAdded = false;

  // Translator mode: true while a response is in-flight (including audio
  // playback). Prevents echo from the speaker triggering a second translation.
  // Subtitles mode: true while the text response is being generated.
  bool _translationInFlight = false;

  // True when we aborted an assistant-drift response and are waiting for the
  // strict-retry response.created — ignores trailing events from the old one.
  bool _ignoringAbortedResponse = false;

  // Prevents _playerSub's playing=false handler from clearing
  // _translationInFlight when we intentionally stop playback during a retry.
  bool _suppressPlayerIdleReset = false;

  // Tracks whether any audio delta arrived for the current translator response
  // so response.done can release _translationInFlight if audio never came.
  bool _audioPlaybackStarted = false;

  // Set to true BEFORE connect(); cleared when session.updated is received.
  // The mic only starts after session.updated so the server has applied
  // create_response:false before any audio arrives.
  bool _pendingSessionReady = false;

  Timer? _transcriptDebounce;
  final StringBuffer _transcriptAccumulator = StringBuffer();

  // Last text passed to _triggerTranslation. Backstop against duplicate calls
  // that slip through the accumulator dedup. Cleared after each completed
  // translation cycle so the same phrase can be translated again next utterance.
  String? _lastTranslatedText;

  /// Whether the current utterance already used a strict-prompt retry.
  bool _strictRetryUsed = false;

  /// Translator mode: translation text held until audio is ready to play.
  String? _pendingTranslatedText;

  bool _translatorMessageCommitted = false;

  /// Only the first audio transcript.done per response is staged.
  bool _translatorTranscriptDoneHandled = false;

  // Replay cache: maps message ID → WAV bytes so the user can re-hear any
  // past translation. Capped at 50 entries to keep memory bounded.
  final _audioCache = <String, Uint8List>{};

  // Post-playback echo gate: after audio playback finishes, room reverberation
  // picked up by the mic can trigger a phantom second translation. This timer
  // blocks new transcriptions for a short window after playing=false so that
  // the acoustic echo has time to die down before VAD starts listening again.
  Timer? _postPlaybackTimer;

  void _init() {
    final langCfg = _prefs.getLanguageConfig();
    final vadSettings = _prefs.getVadSettings();
    final subtitles = _prefs.getSubtitlesEnabled();
    final subCode = _prefs.getSubtitleLanguageCode();
    final subName = _prefs.getSubtitleLanguageName();
    subtitleLanguageNotifier = ValueNotifier<SupportedLanguage>(
      kSupportedLanguages.firstWhere(
        (l) => l.code == subCode,
        orElse: () => SupportedLanguage(subCode, subName, '🌐'),
      ),
    );

    state = state.copyWith(
      languageConfig: langCfg,
      vadThreshold: vadSettings.threshold,
      vadSilenceDurationMs: vadSettings.silenceDurationMs,
      subtitlesEnabled: subtitles,
    );

    _apiEventSub = _api.events.listen(_handleApiEvent);

    _micLevelSub = _audio.micLevelStream.listen((level) {
      // Smooth decay for a crisp, non-jittery UI meter.
      final prev = micLevelNotifier.value;
      final smoothed = level > prev ? level : (prev * 0.65 + level * 0.35);
      micLevelNotifier.value = smoothed < 0.02 ? 0.0 : smoothed;
    });

    // Track connection status and clear stuck in-flight state on disconnect.
    _connectionSub = _api.connectionStatus.listen((connected) {
      state = state.copyWith(isConnected: connected);
      if (!connected && state.isSessionActive) {
        _translationInFlight = false;
        _ignoringAbortedResponse = false;
        _audioPlaybackStarted = false;
        _pendingTranslatedText = null;
        _lastTranslatedText = null;
        _transcriptDebounce?.cancel();
        _transcriptAccumulator.clear();
        _transcriptBuffer.clear();
      } else if (connected && state.isSessionActive) {
        if (state.status == ConversationStatus.error) {
          state = state.copyWith(errorMessage: null);
        }
        if (!_translationInFlight) {
          _setStatus(ConversationStatus.listening);
        }
      }
    });

    // _translationInFlight is cleared here (not in responseDone) for
    // Translator mode so the lock persists through full audio playback.
    // Any audio that slips past the mic gate before playing=false would
    // otherwise trigger a phantom second translation.
    _playerSub = _player.playingStream.listen((playing) {
      if (playing) {
        _audio.setPlaying(true);
        _setStatus(ConversationStatus.speaking);
      } else {
        _audio.setPlaying(false);
        if (_suppressPlayerIdleReset) {
          return;
        }
        _translationInFlight = false;
        _audioPlaybackStarted = false;
        _lastTranslatedText = null; // allow same phrase on the next utterance
        // Start the post-playback echo gate. Room reverberation from the
        // speaker can persist for several hundred ms after audio ends — block
        // new transcriptions for this window to prevent phantom translations.
        _postPlaybackTimer?.cancel();
        _postPlaybackTimer = Timer(const Duration(milliseconds: 800), () {});
        if (state.isSessionActive) {
          _setStatus(ConversationStatus.listening);
        }
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  /// Start a session. Both Translator and Subtitles modes connect to the same
  /// Grok Realtime WebSocket; the session `appMode` drives the system prompt,
  /// response modalities, and translation direction logic.
  Future<void> startSession() async {
    if (state.isSessionActive) await endSession();

    _sessionStartedAt = DateTime.now();
    _audio.setMuted(false);
    isMutedNotifier.value = false;

    state = state.copyWith(
      isSessionActive: true,
      errorMessage: null,
      messages: [],
      partialTranscript: '',
    );
    _setStatus(ConversationStatus.listening);

    final langCfg = state.languageConfig ?? const LanguageConfig();
    final vadSettings = VadSettings(
      threshold: state.vadThreshold,
      silenceDurationMs: state.vadSilenceDurationMs,
    );

    // Set BEFORE connect() so a fast session.updated arriving before connect()
    // resolves still triggers _onSessionReady() and starts the microphone.
    _pendingSessionReady = true;

    await _api.connect(
      languageConfig: langCfg,
      vadSettings: vadSettings,
      appMode: state.appMode,
      voiceId: _prefs.getVoiceId(),
      subtitleTargetLanguage: subtitleLanguageNotifier.value.name,
    );

    _log.i('Session starting (${state.appMode.name}) — '
        'waiting for session.updated before mic.');
  }

  /// Toggle microphone mute during an active session.
  void toggleMute() {
    if (!state.isSessionActive) return;
    final next = !isMutedNotifier.value;
    _audio.setMuted(next);
    isMutedNotifier.value = next;
  }

  /// End the session, save non-empty transcript to History, and release resources.
  Future<void> endSession() async {
    if (state.messages.isNotEmpty) {
      final cfg = state.languageConfig ?? const LanguageConfig();
      final myLang = _prefs.getMyLanguageName();
      final isSubtitles = state.appMode == AppMode.subtitles;
      final l1 = isSubtitles
          ? 'Any'
          : (cfg.lang1Name == 'Auto Detect' ? myLang : cfg.lang1Name);
      final l2 = isSubtitles
          ? subtitleLanguageNotifier.value.name
          : (cfg.autoDetect ? (state.detectedLang2 ?? 'Auto') : cfg.lang2Name);
      await _history.addSession(
        ConversationSession(
          id: _uuid.v4(),
          startedAt: _sessionStartedAt ?? state.messages.first.timestamp,
          endedAt: DateTime.now(),
          mode: state.appMode,
          lang1Name: l1,
          lang2Name: l2,
          messages: List<TranslationMessage>.unmodifiable(state.messages),
        ),
      );
    }
    _sessionStartedAt = null;
    _pendingInitialPhrase = null;
    isMutedNotifier.value = false;
    micLevelNotifier.value = 0.0;
    replayingMessageIdNotifier.value = null;
    _audio.setMuted(false);

    _pendingSessionReady = false;
    _transcriptDebounce?.cancel();
    _postPlaybackTimer?.cancel();
    _transcriptAccumulator.clear();
    _transcriptBuffer.clear();
    _translationInFlight = false;
    _ignoringAbortedResponse = false;
    _audioPlaybackStarted = false;
    _pendingTranslatedText = null;
    _translatorMessageCommitted = false;
    _translatorTranscriptDoneHandled = false;
    _utteranceDetectedLang = null;
    _lastTranslatedText = null;
    _strictRetryUsed = false;
    _audioCache.clear();

    await _micSub?.cancel();
    _micSub = null;

    await _audio.stopRecording();
    await _api.disconnect();
    _suppressPlayerIdleReset = true;
    try {
      await _player.stop();
    } finally {
      _suppressPlayerIdleReset = false;
    }

    state = state.copyWith(
      isSessionActive: false,
      isConnected: false,
      status: ConversationStatus.idle,
      activeSpeaker: null,
      partialTranscript: '',
      errorMessage: null,
      // Clear detected languages so stale badges don't show on next session.
      detectedLang1: null,
      detectedLang2: null,
      detectedLang1Flag: null,
      detectedLang2Flag: null,
    );
    _log.i('Session ended.');
  }

  /// Switch between Translator and Subtitles mode.
  void setAppMode(AppMode mode) {
    state = state.copyWith(appMode: mode);
  }

  /// Update language config (persisted). Updates the live session if active
  /// and clears stale detected-language badges from the previous pair.
  Future<void> setLanguageConfig(LanguageConfig cfg) async {
    _utteranceDetectedLang = null;
    state = state.copyWith(
      languageConfig: cfg,
      detectedLang1: null,
      detectedLang2: null,
      detectedLang1Flag: null,
      detectedLang2Flag: null,
    );
    await _prefs.setLanguageConfig(cfg);
    _applySessionSettingsIfActive();
  }

  /// Update the user's primary language (Settings) and sync the active
  /// language config so the Translate pill updates immediately.
  Future<void> setMyLanguage(String code, String name) async {
    await _prefs.setMyLanguage(code, name);
    final current = state.languageConfig ?? const LanguageConfig();
    final updated = current.copyWith(
      lang1Code: code,
      lang1Name: name,
    );
    await setLanguageConfig(updated);
  }

  /// Update the Subtitles target language independently of Translate's pair.
  /// Applies immediately to an active Subtitles session.
  Future<void> setSubtitleLanguage(String code, String name) async {
    await _prefs.setSubtitleLanguage(code, name);
    final match = kSupportedLanguages.firstWhere(
      (l) => l.code == code,
      orElse: () => SupportedLanguage(code, name, '🌐'),
    );
    subtitleLanguageNotifier.value = match;
    if (state.isSessionActive && state.appMode == AppMode.subtitles) {
      _applySessionSettingsIfActive();
    }
  }

  /// Toggle subtitle visibility (persisted).
  Future<void> toggleSubtitles() async {
    final newVal = !state.subtitlesEnabled;
    state = state.copyWith(subtitlesEnabled: newVal);
    await _prefs.setSubtitlesEnabled(newVal);
  }

  /// Update VAD threshold (persisted). Applies to the live session when active.
  Future<void> setVadThreshold(double threshold) async {
    state = state.copyWith(vadThreshold: threshold);
    await _prefs.setVadSettings(VadSettings(
      threshold: threshold,
      silenceDurationMs: state.vadSilenceDurationMs,
    ));
    _applySessionSettingsIfActive();
  }

  /// Update VAD silence duration (persisted). Applies to the live session when active.
  Future<void> setVadSilenceDuration(int ms) async {
    state = state.copyWith(vadSilenceDurationMs: ms);
    await _prefs.setVadSettings(VadSettings(
      threshold: state.vadThreshold,
      silenceDurationMs: ms,
    ));
    _applySessionSettingsIfActive();
  }

  Future<void> setVoiceId(String voiceId) async {
    await _prefs.setVoiceId(voiceId);
    _applySessionSettingsIfActive(voiceId: voiceId);
  }

  void _applySessionSettingsIfActive({String? voiceId}) {
    if (!state.isSessionActive) return;
    final langCfg = state.languageConfig ?? const LanguageConfig();
    _api.updateSession(
      languageConfig: langCfg,
      vadSettings: VadSettings(
        threshold: state.vadThreshold,
        silenceDurationMs: state.vadSilenceDurationMs,
      ),
      voiceId: voiceId ?? _prefs.getVoiceId(),
      subtitleTargetLanguage: subtitleLanguageNotifier.value.name,
    );
  }

  // ---------------------------------------------------------------------------
  // Event handling
  // ---------------------------------------------------------------------------

  void _handleApiEvent(GrokServerEvent event) {
    // While waiting for a strict-retry response.created, drop trailing events
    // belonging to the aborted assistant-mode response.
    if (_ignoringAbortedResponse) {
      if (event.type == GrokServerEventType.responseCreated) {
        _ignoringAbortedResponse = false;
      } else if (event.type == GrokServerEventType.responseAudioDelta ||
          event.type == GrokServerEventType.responseAudioDone ||
          event.type == GrokServerEventType.responseAudioTranscriptDelta ||
          event.type == GrokServerEventType.responseAudioTranscriptDone ||
          event.type == GrokServerEventType.responseTextDelta ||
          event.type == GrokServerEventType.responseTextDone ||
          event.type == GrokServerEventType.responseDone) {
        return;
      }
    }

    switch (event.type) {
      case GrokServerEventType.sessionCreated:
        _log.d('Session created (waiting for session.updated).');
        break;

      case GrokServerEventType.sessionUpdated:
        _log.d('Session updated — server has applied our settings.');
        if (_pendingSessionReady) {
          _pendingSessionReady = false;
          _onSessionReady();
        }
        break;

      case GrokServerEventType.inputAudioBufferSpeechStarted:
        // Barge-in (Translator): cancel any in-progress audio response.
        if (state.status == ConversationStatus.speaking) {
          _api.cancelResponse();
          unawaited(_player.stop());
        }
        // Only reset to listening when no translation is currently streaming;
        // resetting mid-response in Subtitles mode would drop the in-flight
        // lock and let back-to-back speech interleave two responses.
        if (!_translationInFlight) {
          if (state.appMode == AppMode.subtitles) {
            state = state.copyWith(partialTranscript: '');
          }
          _setStatus(ConversationStatus.listening);
        }
        break;

      case GrokServerEventType.inputAudioBufferSpeechStopped:
        if (_translationInFlight) break;
        // Only switch to translating when we actually have accumulated text;
        // otherwise stay on listening so silence/noise doesn't stall the UI.
        if (_transcriptAccumulator.isNotEmpty) {
          _setStatus(ConversationStatus.translating);
          _transcriptBuffer.clear();
          _transcriptDebounce?.cancel();
          _transcriptDebounce = Timer(
            Duration(
                milliseconds:
                    state.appMode == AppMode.subtitles ? 200 : 300),
            () {
              var full = _transcriptAccumulator.toString().trim();
              _transcriptAccumulator.clear();
              full = _cleanInputTranscript(full);
              if (full.isNotEmpty &&
                  !TranslationTextCleanup.isNoiseTranscript(full) &&
                  !_translationInFlight) {
                _triggerTranslation(full);
              } else if (!_translationInFlight && state.isSessionActive) {
                _setStatus(ConversationStatus.listening);
              }
            },
          );
        }
        break;

      case GrokServerEventType.inputAudioTranscriptionCompleted:
        final rawText = (event.raw?['transcript'] as String? ??
                (event.raw?['transcription'] as Map?)
                    ?.cast<String, dynamic>()['text'] as String? ??
                '')
            .trim();

        if (_translationInFlight) break;

        // Ignore empty or noise-only Whisper hallucinations (e.g. "[Music]").
        if (TranslationTextCleanup.isNoiseTranscript(rawText)) {
          if (state.status == ConversationStatus.translating &&
              state.isSessionActive) {
            _setStatus(ConversationStatus.listening);
          }
          break;
        }

        // Drop transcriptions that arrive during the post-playback echo window.
        if (state.appMode == AppMode.translator &&
            (_postPlaybackTimer?.isActive ?? false)) {
          _log.d('Post-playback echo suppressed: "$rawText"');
          break;
        }

        if (event.detectedLanguage != null &&
            event.detectedLanguage!.trim().isNotEmpty) {
          _recordDetectedLanguage(event.detectedLanguage!);
        }

        if (state.appMode == AppMode.subtitles) {
          // Subtitles: each VAD commit is one complete phrase — use the most
          // recent (most accurate) event, never accumulate multiple events.
          _transcriptAccumulator.clear();
          _transcriptAccumulator.write(rawText);
        } else {
          // Translator: accumulate across multi-commit phrases with dedup.
          final accumulated = _transcriptAccumulator.toString().trim();
          if (accumulated == rawText) break;
          if (accumulated.isNotEmpty && accumulated.endsWith(rawText)) break;
          if (accumulated.isNotEmpty && rawText.startsWith(accumulated)) {
            _transcriptAccumulator.clear();
          }
          _transcriptAccumulator
            ..write(_transcriptAccumulator.isNotEmpty ? ' ' : '')
            ..write(rawText);
        }

        _transcriptDebounce?.cancel();
        _transcriptDebounce = Timer(
          Duration(
              milliseconds:
                  state.appMode == AppMode.subtitles ? 500 : 700),
          () {
            var full = _transcriptAccumulator.toString().trim();
            _transcriptAccumulator.clear();
            full = _cleanInputTranscript(full);
            if (full.isNotEmpty &&
                !TranslationTextCleanup.isNoiseTranscript(full) &&
                !_translationInFlight) {
              _triggerTranslation(full);
            }
          },
        );
        break;

      case GrokServerEventType.responseCreated:
        _setStatus(ConversationStatus.translating);
        _responseMessageAdded = false;
        _translatorTranscriptDoneHandled = false;
        _audioPlaybackStarted = false;
        _transcriptBuffer.clear();
        break;

      case GrokServerEventType.responseAudioDelta:
        if (event.audioDelta != null && event.audioDelta!.isNotEmpty) {
          _audioPlaybackStarted = true;
          if (state.status != ConversationStatus.speaking) {
            _player.beginBuffering();
            _setStatus(ConversationStatus.speaking);
          }
          _player.appendChunk(event.audioDelta!);
        }
        break;

      case GrokServerEventType.responseAudioDone:
        unawaited(_onResponseAudioDone());
        break;

      case GrokServerEventType.responseAudioTranscriptDelta:
        if (event.transcriptDelta != null) {
          final merged = TranslationTextCleanup.appendTranscriptDelta(
            _transcriptBuffer.toString(),
            event.transcriptDelta!,
          );
          _transcriptBuffer
            ..clear()
            ..write(merged);
          state = state.copyWith(partialTranscript: merged);
        }
        break;

      case GrokServerEventType.responseAudioTranscriptDone:
        if (_translatorTranscriptDoneHandled) break;
        _translatorTranscriptDoneHandled = true;
        final rawDone = event.transcriptText ?? _transcriptBuffer.toString();
        final text = TranslationTextCleanup.deduplicateRepeatedPhrase(
          rawDone.trim(),
        );
        if (text.isNotEmpty && !_responseMessageAdded) {
          if (state.appMode == AppMode.translator) {
            if (_stageTranslatorOutput(text)) {
              _responseMessageAdded = true;
            }
          } else if (_addMessage(text)) {
            _responseMessageAdded = true;
          }
        }
        state = state.copyWith(partialTranscript: '');
        _transcriptBuffer.clear();
        break;

      // Text-only response (Subtitles mode): stream translated text directly.
      case GrokServerEventType.responseTextDelta:
        if (event.transcriptDelta != null) {
          final merged = TranslationTextCleanup.appendTranscriptDelta(
            _transcriptBuffer.toString(),
            event.transcriptDelta!,
          );
          _transcriptBuffer
            ..clear()
            ..write(merged);
          // Strip the LANG:[code] prefix while streaming — hide it until the
          // full code is received, then show only the translated text.
          final langPrefixMatch =
              RegExp(r'^LANG:[a-zA-Z]{2,3}\s+').firstMatch(merged);
          final visible = langPrefixMatch != null
              ? merged.substring(langPrefixMatch.end)
              : merged.startsWith('LANG:')
                  ? ''
                  : merged;
          state = state.copyWith(partialTranscript: visible);
        }
        break;

      case GrokServerEventType.responseTextDone:
        final textDone = event.transcriptText ?? _transcriptBuffer.toString();
        if (textDone.isNotEmpty && !_responseMessageAdded) {
          if (_addMessage(textDone)) _responseMessageAdded = true;
        }
        state = state.copyWith(partialTranscript: '');
        _transcriptBuffer.clear();
        break;

      case GrokServerEventType.responseDone:
        if (state.appMode == AppMode.subtitles &&
            !_responseMessageAdded &&
            _transcriptBuffer.isNotEmpty) {
          if (_addMessage(_transcriptBuffer.toString())) {
            _responseMessageAdded = true;
          }
          _transcriptBuffer.clear();
          state = state.copyWith(partialTranscript: '');
        }
        _transcriptBuffer.clear();

        if (state.appMode == AppMode.translator &&
            _pendingTranslatedText != null &&
            !_translatorMessageCommitted) {
          unawaited(_flushTranslatorCommit());
        }
        _responseMessageAdded = false;
        _transcriptAccumulator.clear();
        _transcriptDebounce?.cancel();

        if (state.appMode == AppMode.subtitles) {
          _translationInFlight = false;
          _resetToListening();
        } else if (!_audioPlaybackStarted &&
            !_player.hasBufferedAudio &&
            !_player.isPlaying) {
          // Guard against deadlock when a translator response returns text
          // without any audio (playing=false will never fire in that case).
          _translationInFlight = false;
          _lastTranslatedText = null;
          if (state.isSessionActive) {
            _setStatus(ConversationStatus.listening);
          }
        }
        break;

      case GrokServerEventType.error:
        final errMsg = event.errorMessage ?? 'Unknown API error';
        final lowerErr = errMsg.toLowerCase();
        final isNonCritical = lowerErr.contains('not found') ||
            lowerErr.contains('no response') ||
            lowerErr.contains('cancel');
        if (isNonCritical) {
          // Do NOT reset _translationInFlight here: a harmless delete/cancel
          // error from an earlier turn can arrive while a new response is
          // legitimately in flight.
          _log.w('Non-critical API error (suppressed): $errMsg');
        } else {
          _translationInFlight = false;
          _ignoringAbortedResponse = false;
          _audioPlaybackStarted = false;
          _setError(errMsg);
        }
        break;

      case GrokServerEventType.inputAudioBufferCommitted:
      case GrokServerEventType.unknown:
        break;
    }
  }

  /// Commits a translation to the message list after sanitization.
  ///
  /// Returns false when a strict retry was triggered (caller must not mark the
  /// response as committed yet).
  bool _addMessage(String translatedText) {
    final speaker = _pendingSpeaker ?? Speaker.user1;
    var from = _pendingFrom ?? (state.languageConfig?.lang1Name ?? 'Language 1');
    final to = _pendingTo ?? (state.languageConfig?.lang2Name ?? 'Language 2');
    final original = _cleanInputTranscript(_pendingTranscript ?? '');

    // Extract LANG:[code] prefix the model adds in Subtitles mode.
    String textForSanitization = translatedText.trim();
    if (textForSanitization.startsWith('LANG:')) {
      final wsIdx = textForSanitization.indexOf(RegExp(r'\s'), 5);
      if (wsIdx > 5) {
        final code = textForSanitization.substring(5, wsIdx);
        if (code.length <= 3) {
          final detectedName = _languageNameFromIso(code);
          from = detectedName;
          _recordDetectedLanguage(code);
          textForSanitization = textForSanitization.substring(wsIdx).trimLeft();
        }
      }
    }

    final sanitized = _sanitizeTranslation(textForSanitization);
    if (sanitized.isEmpty) return true;

    if (!_strictRetryUsed &&
        TranslationGuard.shouldRetryStrict(
          output: sanitized,
          originalInput: original,
          targetLanguage: to,
        )) {
      _strictRetryUsed = true;
      _log.w(
        'Assistant-like translation detected; strict retry ($from → $to): '
        '"$sanitized"',
      );
      _abortBadTranslationResponse();
      _retryTranslationStrict();
      return false;
    }

    if (_strictRetryUsed &&
        TranslationGuard.shouldRetryStrict(
          output: sanitized,
          originalInput: original,
          targetLanguage: to,
        )) {
      _log.w(
        'Strict retry still produced assistant-like output; showing anyway: '
        '"$sanitized"',
      );
    }

    final msg = TranslationMessage(
      id: _uuid.v4(),
      speaker: speaker,
      originalText: original,
      translatedText: sanitized,
      fromLanguage: from,
      toLanguage: to,
      timestamp: DateTime.now(),
    );

    final wav = _player.pendingWav;
    if (wav != null) {
      _audioCache[msg.id] = wav;
      _player.clearPendingWav();
      if (_audioCache.length > 50) {
        _audioCache.remove(_audioCache.keys.first);
      }
    }

    state = state.copyWith(
      messages: [...state.messages, msg],
      activeSpeaker: speaker,
    );
    return true;
  }

  /// Discard a bad model response (assistant drift) before a strict retry.
  void _abortBadTranslationResponse() {
    _responseMessageAdded = true;
    _ignoringAbortedResponse = true;
    _pendingTranslatedText = null;
    _translatorTranscriptDoneHandled = true;
    _audioPlaybackStarted = false;
    _transcriptBuffer.clear();
    _player.clearPendingWav();

    // Suppress playing=false idle reset so the retry stays locked in-flight.
    _suppressPlayerIdleReset = true;
    unawaited(_player.stop().whenComplete(() {
      _suppressPlayerIdleReset = false;
    }));
    _api.cancelResponse();
    state = state.copyWith(partialTranscript: '');
    if (state.appMode == AppMode.translator) {
      _setStatus(ConversationStatus.translating);
    }
  }

  /// Translator: validate output, stage text, and commit once audio is ready.
  bool _stageTranslatorOutput(String translatedText) {
    final original = _pendingTranscript ?? '';
    final to = _pendingTo ?? _prefs.getMyLanguageName();
    final sanitized = TranslationTextCleanup.deduplicateRepeatedPhrase(
      _sanitizeTranslation(translatedText.trim()),
    );
    if (sanitized.isEmpty) return true;

    if (!_strictRetryUsed &&
        TranslationGuard.shouldRetryStrict(
          output: sanitized,
          originalInput: original,
          targetLanguage: to,
        )) {
      _strictRetryUsed = true;
      _log.w('Assistant-like translation detected; strict retry: "$sanitized"');
      _abortBadTranslationResponse();
      _retryTranslationStrict();
      return false;
    }

    _pendingTranslatedText = sanitized;
    state = state.copyWith(partialTranscript: sanitized);
    return true;
  }

  Future<void> _onResponseAudioDone() async {
    if (_player.hasBufferedAudio) {
      await _player.finishAndPlay();
    }
    await _flushTranslatorCommit();
  }

  Future<void> _flushTranslatorCommit() async {
    if (state.appMode != AppMode.translator ||
        _translatorMessageCommitted ||
        _pendingTranslatedText == null) {
      return;
    }
    // Claim before any await so response.done cannot double-commit.
    _translatorMessageCommitted = true;
    final text = _pendingTranslatedText!;
    if (!_player.hasBufferedAudio && _player.pendingWav == null) {
      _log.w('Translator response had no audio; showing text only.');
    }
    _finalizePendingLanguages(
      _pendingTranscript ?? '',
      _pendingFrom ?? 'auto',
      _pendingTo ?? _prefs.getMyLanguageName(),
      _prefs.getMyLanguageName(),
    );
    _addMessageDirect(text);
    _pendingTranslatedText = null;
    state = state.copyWith(partialTranscript: '');
  }

  /// Add a validated translation to the message list (no guard re-check).
  void _addMessageDirect(String translatedText) {
    final speaker = _pendingSpeaker ?? Speaker.user1;
    final from = _pendingFrom ?? (state.languageConfig?.lang1Name ?? 'Language 1');
    final to = _pendingTo ?? (state.languageConfig?.lang2Name ?? 'Language 2');
    final original = _cleanInputTranscript(_pendingTranscript ?? '');

    final msg = TranslationMessage(
      id: _uuid.v4(),
      speaker: speaker,
      originalText: original,
      translatedText: translatedText,
      fromLanguage: from,
      toLanguage: to,
      timestamp: DateTime.now(),
    );

    final wav = _player.pendingWav;
    if (wav != null) {
      _audioCache[msg.id] = wav;
      _player.clearPendingWav();
      if (_audioCache.length > 50) {
        _audioCache.remove(_audioCache.keys.first);
      }
    }

    state = state.copyWith(
      messages: [...state.messages, msg],
      activeSpeaker: speaker,
    );
  }

  /// Re-issue the current utterance with [GrokApiService.requestTranslation] strict mode.
  void _retryTranslationStrict() {
    final transcript = _pendingTranscript?.trim();
    if (transcript == null || transcript.isEmpty) {
      _ignoringAbortedResponse = false;
      _translationInFlight = false;
      _resetToListening();
      return;
    }

    final textOnly = state.appMode == AppMode.subtitles;
    final fromLang =
        _pendingFrom ?? (state.languageConfig?.lang1Name ?? 'Language 1');
    final toLang = textOnly
        ? subtitleLanguageNotifier.value.name
        : (_pendingTo ?? (state.languageConfig?.lang2Name ?? 'Language 2'));
    _responseMessageAdded = false;
    _pendingTranslatedText = null;
    _translatorMessageCommitted = false;
    _translatorTranscriptDoneHandled = false;
    _audioPlaybackStarted = false;
    _translationInFlight = true;
    _log.i('[STRICT RETRY ${textOnly ? "subtitle" : "voice"} '
        '$fromLang → $toLang] "$transcript"');

    final myLang = _prefs.getMyLanguageName();
    _api.requestTranslation(
      transcript: transcript,
      fromLanguage: fromLang,
      toLanguage: toLang,
      textOnly: textOnly,
      myLanguage: fromLang == 'auto' ? myLang : null,
      pairLang1: _pendingPairLang1,
      pairLang2: _pendingPairLang2,
      strict: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Test / debug API
  // ---------------------------------------------------------------------------

  /// Inject arbitrary text directly into the translation pipeline, bypassing
  /// the microphone and VAD. Useful for testing translation logic without
  /// needing to speak. No-op if no session is active or a translation is
  /// already in flight.
  void translateText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || !state.isSessionActive || _translationInFlight) {
      return;
    }
    _log.i('[TEST INPUT] "$trimmed"');
    _triggerTranslation(trimmed);
  }

  // ---------------------------------------------------------------------------
  // Replay API
  // ---------------------------------------------------------------------------

  /// Whether [messageId] has cached audio that can be replayed.
  bool hasAudio(String messageId) => _audioCache.containsKey(messageId);

  /// Whether a concrete partner language is configured or detected.
  bool get hasPartnerLanguage {
    final cfg = state.languageConfig ?? const LanguageConfig();
    if (!cfg.autoDetect && cfg.lang2Code != 'auto') return true;
    return _knownPartnerLanguage(_prefs.getMyLanguageName()) != null;
  }

  /// Translate and speak a Discover phrasebook item with one tap.
  /// If a Translator session is already active & connected, fires right away;
  /// otherwise starts a session and translates as soon as `session.updated` arrives.
  Future<void> speakPhrase(String phrase) async {
    final trimmed = phrase.trim();
    if (trimmed.isEmpty) return;

    if (state.appMode != AppMode.translator) {
      if (state.isSessionActive) await endSession();
      setAppMode(AppMode.translator);
    }

    if (state.isSessionActive && state.isConnected && !_translationInFlight) {
      _utteranceDetectedLang = _prefs.getMyLanguageName();
      _triggerTranslation(trimmed);
    } else {
      _pendingInitialPhrase = trimmed;
      if (!state.isSessionActive) {
        await startSession();
      }
    }
  }

  /// Replay the audio for [messageId]. No-op if audio is unavailable or a
  /// translation is currently in flight.
  Future<void> replayMessage(String messageId) async {
    final wav = _audioCache[messageId];
    if (wav == null || _translationInFlight) return;
    replayingMessageIdNotifier.value = messageId;
    try {
      await _player.playWav(wav);
    } finally {
      if (replayingMessageIdNotifier.value == messageId) {
        replayingMessageIdNotifier.value = null;
      }
    }
  }

  /// Called once we have a full transcript — fires one translation request.
  ///
  /// Both Translator and Subtitles modes call this method.
  ///   Translator: audio + text response, language-aware routing.
  ///   Subtitles:  text-only response, always FROM detected lang TO target.
  void _triggerTranslation(String transcript) {
    transcript = _cleanInputTranscript(transcript);
    if (transcript.isEmpty ||
        TranslationTextCleanup.isNoiseTranscript(transcript)) {
      return;
    }

    // Heuristic hint overrides Whisper language metadata for THIS utterance.
    final hintCode = TranscriptLanguageHint.inferIsoCode(transcript);
    if (hintCode != null) {
      _log.i('Transcript language hint: $hintCode for "$transcript"');
      _recordDetectedLanguage(hintCode);
    }

    final utteranceLang = _utteranceDetectedLang;
    _utteranceDetectedLang = null; // consume once per utterance

    // Backstop against duplicate calls for the same utterance.
    if (transcript == _lastTranslatedText) {
      _log.d('Duplicate transcript suppressed: "$transcript"');
      return;
    }
    _lastTranslatedText = transcript;

    final cfg = state.languageConfig ?? const LanguageConfig();
    final textOnly = state.appMode == AppMode.subtitles;
    final myLang = _prefs.getMyLanguageName();

    String fromLang;
    String toLang;
    Speaker speaker;
    String? pairLang1;
    String? pairLang2;

    if (state.appMode == AppMode.subtitles) {
      fromLang = utteranceLang ?? '';
      toLang = subtitleLanguageNotifier.value.name;
      speaker = Speaker.user1;

      // Only skip the model call when THIS utterance was explicitly identified
      // as already being in the target language.
      if (utteranceLang != null &&
          TranslationGuard.languageNamesMatch(utteranceLang, toLang)) {
        _pendingFrom = utteranceLang;
        _pendingTo = toLang;
        _pendingSpeaker = speaker;
        _pendingTranscript = transcript;
        _addMessage(transcript);
        _resetToListening();
        return;
      }
    } else if (cfg.autoDetect) {
      final partnerLang = _knownPartnerLanguage(myLang);

      if (utteranceLang != null &&
          !TranslationGuard.languageNamesMatch(utteranceLang, myLang)) {
        // Foreign speech detected → always translate into myLang.
        fromLang = utteranceLang;
        toLang = myLang;
        speaker = Speaker.user2;
      } else if (utteranceLang != null &&
          TranslationGuard.languageNamesMatch(utteranceLang, myLang)) {
        // User spoke their own language (myLang).
        if (partnerLang != null) {
          fromLang = myLang;
          toLang = partnerLang;
          speaker = Speaker.user1;
        } else {
          // No partner language known yet — do NOT guess German or trigger
          // assistant mode. Prompt the user gracefully.
          _lastTranslatedText = null;
          state = state.copyWith(
            partialTranscript:
                'Tap "Auto" above or let the other speaker talk first',
          );
          _setStatus(ConversationStatus.listening);
          return;
        }
      } else {
        // Utterance language unknown (e.g. Whisper omitted language metadata).
        if (partnerLang != null) {
          // Both myLang and partnerLang are known — let the model route
          // strictly between those two languages.
          fromLang = 'auto';
          toLang = myLang;
          pairLang1 = myLang;
          pairLang2 = partnerLang;
          speaker = Speaker.user2;
        } else {
          // First utterance before any partner language is known — let the
          // strict biDir prompt translate foreign speech → myLang.
          fromLang = 'auto';
          toLang = myLang;
          speaker = Speaker.user2;
        }
      }
    } else {
      // Fixed language pair (e.g. English ↔ French).
      // Use detected language when available so speaking French first or
      // speaking twice in a row always translates in the RIGHT direction.
      if (utteranceLang != null &&
          TranslationGuard.languageNamesMatch(utteranceLang, cfg.lang1Name)) {
        fromLang = cfg.lang1Name;
        toLang = cfg.lang2Name;
        speaker = Speaker.user1;
      } else if (utteranceLang != null &&
          TranslationGuard.languageNamesMatch(utteranceLang, cfg.lang2Name)) {
        fromLang = cfg.lang2Name;
        toLang = cfg.lang1Name;
        speaker = Speaker.user2;
      } else {
        // Language wasn't confidently identified — let the model choose
        // strictly between cfg.lang1Name and cfg.lang2Name instead of blindly
        // forcing the wrong direction.
        fromLang = cfg.lang1Name;
        toLang = cfg.lang2Name;
        pairLang1 = cfg.lang1Name;
        pairLang2 = cfg.lang2Name;
        speaker = Speaker.user1;
      }
    }

    _pendingSpeaker = speaker;
    _pendingTranscript = transcript;
    _pendingPairLang1 = pairLang1;
    _pendingPairLang2 = pairLang2;
    _finalizePendingLanguages(transcript, fromLang, toLang, myLang);
    _pendingTranslatedText = null;
    _translatorMessageCommitted = false;
    _translatorTranscriptDoneHandled = false;
    _audioPlaybackStarted = false;
    _responseMessageAdded = false;
    _strictRetryUsed = false;
    _translationInFlight = true;
    _setStatus(ConversationStatus.translating);

    _log.i('[${textOnly ? "subtitle" : "voice"} '
        '${pairLang1 != null ? "$pairLang1↔$pairLang2" : "$fromLang → $toLang"}] '
        '"$transcript"');

    _api.requestTranslation(
      transcript: transcript,
      fromLanguage: fromLang,
      toLanguage: toLang,
      textOnly: textOnly,
      myLanguage: fromLang == 'auto' ? myLang : null,
      pairLang1: pairLang1,
      pairLang2: pairLang2,
    );
  }

  /// Remove any prompt framing the model may echo back verbatim.
  String _sanitizeTranslation(String text) {
    var cleaned = text;
    cleaned = cleaned.replaceAll(RegExp(r'LANG:[a-zA-Z]{2,5}\s*'), '');
    cleaned = cleaned.replaceAll(RegExp(r'</?utterance>', caseSensitive: false), '');
    cleaned = cleaned.replaceAll(RegExp(r'\s+[Ee][Nn][Dd]\s*$'), '');
    cleaned = cleaned.replaceAll(RegExp(r'^SUBTITLE_TASK\s*\|[^\n]*\n?', multiLine: true), '');
    cleaned = cleaned.replaceAll(RegExp(r'^TRANSLATE\s*\|[^\n]*\n?', multiLine: true), '');
    cleaned = cleaned.replaceAll(RegExp(r'^INPUT:\s*', multiLine: true), '');
    cleaned = cleaned.replaceAll(RegExp(r'\[TEXT_TO_TRANSLATE[^\]]*\]'), '');
    cleaned = cleaned.replaceAll(RegExp(r'\[/TEXT_TO_TRANSLATE\]'), '');
    cleaned = cleaned.trim();
    if (cleaned.startsWith('"') && cleaned.endsWith('"') && cleaned.length >= 2) {
      cleaned = cleaned.substring(1, cleaned.length - 1).trim();
    }
    return TranslationTextCleanup.deduplicateRepeatedPhrase(cleaned);
  }

  /// Resolve pill / bubble language labels from transcript + session state.
  void _finalizePendingLanguages(
    String transcript,
    String fromLang,
    String toLang,
    String myLang,
  ) {
    // Subtitles mode always targets the Subtitles pill language — never let
    // Translate mode's languageConfig overwrite _pendingTo.
    if (state.appMode == AppMode.subtitles) {
      final inferredCode = TranscriptLanguageHint.inferIsoCode(transcript);
      _pendingFrom = inferredCode != null
          ? _languageNameFromIso(inferredCode)
          : (fromLang.isNotEmpty ? fromLang : 'Detected');
      _pendingTo = subtitleLanguageNotifier.value.name;
      return;
    }

    final cfg = state.languageConfig;
    final inferredCode = TranscriptLanguageHint.inferIsoCode(transcript);
    if (inferredCode != null) {
      final inferredName = _languageNameFromIso(inferredCode);
      _pendingFrom = inferredName;
      if (cfg != null && !cfg.autoDetect) {
        _pendingTo =
            TranslationGuard.languageNamesMatch(inferredName, cfg.lang1Name)
                ? cfg.lang2Name
                : cfg.lang1Name;
      } else {
        _pendingTo = myLang;
      }
      return;
    }

    var from = fromLang == 'auto'
        ? (_knownPartnerLanguage(myLang) ?? 'Detected')
        : fromLang;
    var to = toLang;

    if (TranslationGuard.languageNamesMatch(from, to)) {
      if (!TranslationGuard.languageNamesMatch(from, myLang)) {
        to = myLang;
      } else {
        from = _knownPartnerLanguage(myLang) ?? 'Detected';
        to = myLang;
      }
    }

    _pendingFrom = from;
    _pendingTo = to;
  }

  String _languageNameFromIso(String isoCode) {
    final code = isoCode.toLowerCase().split('-').first;
    return kSupportedLanguages
        .firstWhere(
          (l) => l.code == code,
          orElse: () => SupportedLanguage(code, _capitalize(code), '🌐'),
        )
        .name;
  }

  /// Record the language detected for the current utterance and update the
  /// session's detected language pills consistently (`detectedLang1` = myLang,
  /// `detectedLang2` = partner language in auto-detect mode).
  void _recordDetectedLanguage(String isoCode) {
    final code = isoCode.toLowerCase().split('-').first;
    if (code.isEmpty || code == 'auto') return;

    final match = kSupportedLanguages.firstWhere(
      (l) => l.code == code,
      orElse: () => SupportedLanguage(code, _capitalize(code), '🌐'),
    );
    _utteranceDetectedLang = match.name;

    final myLang = _prefs.getMyLanguageName();
    final myCode = _prefs.getMyLanguageCode();
    final myMatch = kSupportedLanguages.firstWhere(
      (l) => l.code == myCode,
      orElse: () => SupportedLanguage(myCode, myLang, '🌐'),
    );

    if (TranslationGuard.languageNamesMatch(match.name, myLang)) {
      state = state.copyWith(
        detectedLang1: myMatch.name,
        detectedLang1Flag: myMatch.flag,
        activeSpeaker: Speaker.user1,
      );
    } else {
      state = state.copyWith(
        detectedLang1: state.detectedLang1 ?? myMatch.name,
        detectedLang1Flag: state.detectedLang1Flag ?? myMatch.flag,
        detectedLang2: match.name,
        detectedLang2Flag: match.flag,
        activeSpeaker: Speaker.user2,
      );
    }
  }

  String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  /// Returns the partner language if one has been detected or configured,
  /// or `null` if no non-[myLang] partner language is known yet.
  String? _knownPartnerLanguage(String myLang) {
    final d2 = state.detectedLang2;
    if (d2 != null && !TranslationGuard.languageNamesMatch(d2, myLang)) {
      return d2;
    }
    final d1 = state.detectedLang1;
    if (d1 != null && !TranslationGuard.languageNamesMatch(d1, myLang)) {
      return d1;
    }
    final cfg = state.languageConfig;
    if (cfg != null &&
        cfg.lang2Code != 'auto' &&
        !TranslationGuard.languageNamesMatch(cfg.lang2Name, myLang)) {
      return cfg.lang2Name;
    }
    return null;
  }

  /// Called when session.updated is received — starts the mic now that the
  /// server has applied create_response:false and the session instructions.
  Future<void> _onSessionReady() async {
    if (_micSub != null) return; // already started (reconnect path)
    final micStarted = await _audio.startRecording();
    if (!micStarted) {
      _setError('Microphone permission denied or unavailable.');
      return;
    }
    _micSub = _audio.micAudioChunks.listen((b64chunk) {
      _api.appendAudio(b64chunk);
    });
    _log.i('Mic started after session.updated confirmed.');

    // If the user tapped a Discover phrase while idle, speak it now.
    final queued = _pendingInitialPhrase;
    if (queued != null && !_translationInFlight) {
      _pendingInitialPhrase = null;
      _utteranceDetectedLang = _prefs.getMyLanguageName();
      _triggerTranslation(queued);
    }
  }

  /// Whisper echo + misheard French + repeated phrases (all modes).
  String _cleanInputTranscript(String text) {
    final trimmed = text.trim();
    final corrected = TranscriptCorrection.correct(
      trimmed,
      languageConfig: state.languageConfig,
      detectedLang1: state.detectedLang1,
      detectedLang2: state.detectedLang2,
    );
    return TranslationTextCleanup.deduplicateRepeatedPhrase(
      TranslationTextCleanup.deduplicateConsecutiveEcho(corrected),
    );
  }

  /// Reset back to listening after a Subtitles translation completes or an
  /// error occurs (no audio playback path exists to trigger the reset).
  void _resetToListening() {
    if (!state.isSessionActive) return;
    _translationInFlight = false;
    _ignoringAbortedResponse = false;
    _audioPlaybackStarted = false;
    _lastTranslatedText = null; // allow same phrase on the next utterance
    _transcriptBuffer.clear();
    state = state.copyWith(partialTranscript: '');
    _setStatus(ConversationStatus.listening);
  }

  void _setStatus(ConversationStatus status) {
    if (state.status != status) {
      state = state.copyWith(status: status);
    }
  }

  void _setError(String message) {
    _log.e('Error: $message');
    state = state.copyWith(
      status: ConversationStatus.error,
      errorMessage: message,
    );
  }

  @override
  void dispose() {
    _transcriptDebounce?.cancel();
    _postPlaybackTimer?.cancel();
    _apiEventSub?.cancel();
    _micSub?.cancel();
    _micLevelSub?.cancel();
    _connectionSub?.cancel();
    _playerSub?.cancel();
    isMutedNotifier.dispose();
    micLevelNotifier.dispose();
    replayingMessageIdNotifier.dispose();
    subtitleLanguageNotifier.dispose();
    super.dispose();
  }
}
