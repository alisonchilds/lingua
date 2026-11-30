import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/conversation_models.dart';
import '../models/session_history.dart';

/// Thin wrapper around SharedPreferences for persisting user settings and
/// local conversation history.
///
/// API keys are managed exclusively server-side via the Cloudflare Worker
/// proxy. No API key is ever stored on device.
class PreferencesService {
  static const _keyLanguageConfig = 'language_config';
  static const _keyVadSettings = 'vad_settings';
  static const _keySubtitlesEnabled = 'subtitles_enabled';
  static const _keyMyLanguageCode = 'my_language_code';
  static const _keyMyLanguageName = 'my_language_name';
  static const _keySubtitleLanguageCode = 'subtitle_language_code';
  static const _keySubtitleLanguageName = 'subtitle_language_name';
  static const _keyVoiceId = 'voice_id';
  static const _keySessionHistory = 'session_history_v1';
  static const _maxHistorySessions = 30;

  final SharedPreferences _prefs;
  PreferencesService(this._prefs);

  static Future<PreferencesService> create() async {
    final prefs = await SharedPreferences.getInstance();
    return PreferencesService(prefs);
  }

  // Language config
  LanguageConfig getLanguageConfig() {
    final raw = _prefs.getString(_keyLanguageConfig);
    // Default: user's own language on the left, auto-detect on the right.
    final defaultCfg = LanguageConfig(
      lang1Code: getMyLanguageCode(),
      lang1Name: getMyLanguageName(),
      autoDetect: true,
    );
    if (raw == null) return defaultCfg;
    try {
      return LanguageConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return defaultCfg;
    }
  }

  Future<void> setLanguageConfig(LanguageConfig cfg) =>
      _prefs.setString(_keyLanguageConfig, jsonEncode(cfg.toJson()));

  // VAD settings
  VadSettings getVadSettings() {
    final raw = _prefs.getString(_keyVadSettings);
    if (raw == null) return const VadSettings();
    try {
      return VadSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const VadSettings();
    }
  }

  Future<void> setVadSettings(VadSettings settings) =>
      _prefs.setString(_keyVadSettings, jsonEncode(settings.toJson()));

  // Subtitles
  bool getSubtitlesEnabled() => _prefs.getBool(_keySubtitlesEnabled) ?? true;
  Future<void> setSubtitlesEnabled(bool value) =>
      _prefs.setBool(_keySubtitlesEnabled, value);

  // Voice — built-in voice name ('eve', 'ara', 'rex', 'sal', 'leo') or a
  // custom voice_id created in the xAI console. Defaults to 'eve'.
  String getVoiceId() => _prefs.getString(_keyVoiceId) ?? 'eve';
  Future<void> setVoiceId(String id) => _prefs.setString(_keyVoiceId, id);

  // My Language — the user's own primary language.
  String getMyLanguageCode() => _prefs.getString(_keyMyLanguageCode) ?? 'en';
  String getMyLanguageName() => _prefs.getString(_keyMyLanguageName) ?? 'English';

  Future<void> setMyLanguage(String code, String name) async {
    await _prefs.setString(_keyMyLanguageCode, code);
    await _prefs.setString(_keyMyLanguageName, name);
  }

  // Subtitles Target Language — independent from Translate's language pair.
  // Defaults to My Language until explicitly changed on the Subtitles tab.
  String getSubtitleLanguageCode() =>
      _prefs.getString(_keySubtitleLanguageCode) ?? getMyLanguageCode();
  String getSubtitleLanguageName() =>
      _prefs.getString(_keySubtitleLanguageName) ?? getMyLanguageName();

  Future<void> setSubtitleLanguage(String code, String name) async {
    await _prefs.setString(_keySubtitleLanguageCode, code);
    await _prefs.setString(_keySubtitleLanguageName, name);
  }

  // Session history (newest first, capped at _maxHistorySessions)
  List<ConversationSession> getSessionHistory() {
    final raw = _prefs.getString(_keySessionHistory);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(ConversationSession.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveSessionHistory(List<ConversationSession> sessions) async {
    final capped = sessions.take(_maxHistorySessions).toList();
    await _prefs.setString(
      _keySessionHistory,
      jsonEncode(capped.map((s) => s.toJson()).toList()),
    );
  }
}
