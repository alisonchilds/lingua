import 'package:flutter_test/flutter_test.dart';
import 'package:grok_translate/utils/translation_guard.dart';

void main() {
  group('TranslationGuard', () {
    test('detects common English assistant phrases', () {
      expect(
        TranslationGuard.looksLikeAssistantReply(
          'Hello! How can I help you today?',
          'Hello',
        ),
        isTrue,
      );
      expect(
        TranslationGuard.looksLikeAssistantReply('Bonjour', 'Hello'),
        isFalse,
      );
    });

    test('detects non-English assistant phrases', () {
      expect(
        TranslationGuard.looksLikeAssistantReply(
          'Bonjour ! Comment puis-je vous aider aujourd\'hui ?',
          'Hello',
        ),
        isTrue,
      );
      expect(
        TranslationGuard.looksLikeAssistantReply(
          '¡Hola! ¿Cómo puedo ayudarte?',
          'Hello',
        ),
        isTrue,
      );
      expect(
        TranslationGuard.looksLikeAssistantReply(
          'Hallo! Wie kann ich Ihnen helfen?',
          'Hello',
        ),
        isTrue,
      );
    });

    test('detects answering a wellbeing question instead of translating it', () {
      expect(
        TranslationGuard.looksLikeAssistantReply(
          "I'm doing well, thanks! How about you?",
          'Comment allez-vous?',
        ),
        isTrue,
      );
      expect(
        TranslationGuard.looksLikeAssistantReply(
          'Je vais très bien, merci !',
          'How are you?',
        ),
        isTrue,
      );
    });

    test('does NOT falsely flag valid translations of greetings and questions', () {
      expect(
        TranslationGuard.shouldRetryStrict(
          output: 'How are you?',
          originalInput: 'Comment allez-vous ?',
          targetLanguage: 'English',
        ),
        isFalse,
      );
      expect(
        TranslationGuard.shouldRetryStrict(
          output: 'Good morning',
          originalInput: 'Guten Morgen',
          targetLanguage: 'English',
        ),
        isFalse,
      );
      expect(
        TranslationGuard.shouldRetryStrict(
          output: 'Merci beaucoup.',
          originalInput: 'Thank you very much.',
          targetLanguage: 'French',
        ),
        isFalse,
      );
      expect(
        TranslationGuard.shouldRetryStrict(
          output: 'Oui, ça va très bien.',
          originalInput: 'Yes, I am doing very well.',
          targetLanguage: 'French',
        ),
        isFalse,
      );
      expect(
        TranslationGuard.shouldRetryStrict(
          output: 'Muchas gracias, amigo.',
          originalInput: 'Thank you very much, friend.',
          targetLanguage: 'Spanish',
        ),
        isFalse,
      );
    });

    test('languageNamesMatch is case insensitive', () {
      expect(
        TranslationGuard.languageNamesMatch('English', 'english'),
        isTrue,
      );
    });

    test('detects multilingual garbage', () {
      expect(
        TranslationGuard.looksLikeMultilingualGarbage(
          '你好 ? Bonjour. Bonjour. Hello.',
          'English',
        ),
        isTrue,
      );
      expect(
        TranslationGuard.looksLikeMultilingualGarbage(
          'Bonjour. Hello.',
          'French',
          originalInput: 'Good day',
        ),
        isTrue,
      );
      // CJK is allowed when target IS Chinese
      expect(
        TranslationGuard.looksLikeMultilingualGarbage(
          '你好，请问洗手间在哪里？',
          'Chinese',
        ),
        isFalse,
      );
      // CJK output when target is French must be flagged
      expect(
        TranslationGuard.looksLikeMultilingualGarbage(
          'レッド。ふむ。それは正しくないかもしれない。',
          'French',
          originalInput: 'Red. Hm. Maybe that isn\'t right.',
        ),
        isTrue,
      );
      // Bilingual English + Japanese echo-then-translate must be flagged
      expect(
        TranslationGuard.looksLikeMultilingualGarbage(
          'It could be blue and white striped. Yeah. Yeah, red is too weird. 青と白のストライプかもしれない。うん。うん、赤は変すぎる。',
          'Japanese',
          originalInput: 'It could be blue and',
        ),
        isTrue,
      );
      // Clean Japanese translation with short acronym like "FBI" stays valid
      expect(
        TranslationGuard.looksLikeMultilingualGarbage(
          '黒いタイ？それなら彼は小さなFBIエージェントみたいに見える。',
          'Japanese',
          originalInput: 'Black tie? Then he looks like a little FBI agent.',
        ),
        isFalse,
      );
    });

    test('detects greeting chat not present in input', () {
      expect(
        TranslationGuard.shouldRetryStrict(
          output: 'Hello. How are you? How\'s it going?',
          originalInput: 'What should',
          targetLanguage: 'German',
        ),
        isTrue,
      );
    });

    test('shouldRetryStrict combines assistant and multilingual checks', () {
      expect(
        TranslationGuard.shouldRetryStrict(
          output: 'Hello! How can I help you today?',
          originalInput: 'Hello',
          targetLanguage: 'French',
        ),
        isTrue,
      );
      expect(
        TranslationGuard.shouldRetryStrict(
          output: 'Bonjour',
          originalInput: 'Hello',
          targetLanguage: 'French',
        ),
        isFalse,
      );
      expect(
        TranslationGuard.shouldRetryStrict(
          output: '',
          originalInput: 'Hello',
          targetLanguage: 'French',
        ),
        isFalse,
      );
    });
  });
}
