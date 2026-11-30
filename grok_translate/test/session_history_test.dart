import 'package:flutter_test/flutter_test.dart';
import 'package:grok_translate/models/conversation_models.dart';
import 'package:grok_translate/models/session_history.dart';

void main() {
  group('ConversationSession', () {
    test('round-trips through JSON cleanly', () {
      final started = DateTime(2026, 11, 29, 15, 0);
      final ended = DateTime(2026, 11, 29, 15, 5);
      final session = ConversationSession(
        id: 'sess-1',
        startedAt: started,
        endedAt: ended,
        mode: AppMode.translator,
        lang1Name: 'English',
        lang2Name: 'French',
        messages: [
          TranslationMessage(
            id: 'msg-1',
            speaker: Speaker.user2,
            originalText: 'Bonjour',
            translatedText: 'Hello',
            fromLanguage: 'French',
            toLanguage: 'English',
            timestamp: started,
          ),
        ],
      );

      final restored = ConversationSession.fromJson(session.toJson());
      expect(restored.id, 'sess-1');
      expect(restored.title, 'English ↔ French');
      expect(restored.mode, AppMode.translator);
      expect(restored.messages.length, 1);
      expect(restored.messages.first.originalText, 'Bonjour');
      expect(restored.messages.first.translatedText, 'Hello');
    });
  });
}
