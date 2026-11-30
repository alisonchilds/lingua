import 'conversation_models.dart';

/// A completed translation or subtitles session persisted locally for History.
class ConversationSession {
  const ConversationSession({
    required this.id,
    required this.startedAt,
    required this.endedAt,
    required this.mode,
    required this.lang1Name,
    required this.lang2Name,
    required this.messages,
  });

  final String id;
  final DateTime startedAt;
  final DateTime endedAt;
  final AppMode mode;
  final String lang1Name;
  final String lang2Name;
  final List<TranslationMessage> messages;

  String get title => mode == AppMode.subtitles
      ? 'Subtitles → $lang2Name'
      : '$lang1Name ↔ $lang2Name';

  Map<String, dynamic> toJson() => {
        'id': id,
        'startedAt': startedAt.toIso8601String(),
        'endedAt': endedAt.toIso8601String(),
        'mode': mode.name,
        'lang1Name': lang1Name,
        'lang2Name': lang2Name,
        'messages': messages.map((m) => m.toJson()).toList(),
      };

  factory ConversationSession.fromJson(Map<String, dynamic> json) {
    final modeName = json['mode'] as String? ?? AppMode.translator.name;
    final mode = AppMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => AppMode.translator,
    );
    final rawMessages = (json['messages'] as List<dynamic>? ?? const []);
    return ConversationSession(
      id: json['id'] as String? ?? '',
      startedAt: DateTime.tryParse(json['startedAt'] as String? ?? '') ??
          DateTime.now(),
      endedAt: DateTime.tryParse(json['endedAt'] as String? ?? '') ??
          DateTime.now(),
      mode: mode,
      lang1Name: json['lang1Name'] as String? ?? 'English',
      lang2Name: json['lang2Name'] as String? ?? 'Auto',
      messages: rawMessages
          .whereType<Map<String, dynamic>>()
          .map(TranslationMessage.fromJson)
          .toList(),
    );
  }
}
