/// Detects and mitigates Grok "assistant mode" — conversational replies instead
/// of pure translations.
class TranslationGuard {
  TranslationGuard._();

  /// Phrases that almost exclusively come from an AI assistant breaking
  /// character (English + common European languages). Checked against the
  /// source text so we don't flag them if the speaker literally said them.
  static final _assistantPhrases = [
    // English assistant drift
    RegExp(r"how can i help", caseSensitive: false),
    RegExp(r"how may i help", caseSensitive: false),
    RegExp(r"what can i do for you", caseSensitive: false),
    RegExp(r"what would you like", caseSensitive: false),
    RegExp(r"i'?m here to help", caseSensitive: false),
    RegExp(r"i'?d be happy to", caseSensitive: false),
    RegExp(r"happy to help", caseSensitive: false),
    RegExp(r"glad you (said|asked)", caseSensitive: false),
    RegExp(r"anything else i can", caseSensitive: false),
    RegExp(r"let me know if you need", caseSensitive: false),
    RegExp(r"as an ai\b", caseSensitive: false),
    RegExp(r"i'?m grok\b", caseSensitive: false),
    RegExp(r"i am grok\b", caseSensitive: false),
    RegExp(r"can you hear me\b", caseSensitive: false),
    RegExp(r"what'?s on your mind", caseSensitive: false),
    RegExp(r"here(?:'s| is) the translation", caseSensitive: false),
    RegExp(r"the translation (?:is|would be)", caseSensitive: false),
    RegExp(r"translates? to\b", caseSensitive: false),
    RegExp(r"hello[!,.]?\s+how can", caseSensitive: false),
    RegExp(r"how about you\??\s*$", caseSensitive: false),
    // French assistant drift
    RegExp(r"comment puis-je vous aider", caseSensitive: false),
    RegExp(r"en quoi puis-je vous aider", caseSensitive: false),
    RegExp(r"que puis-je faire pour vous", caseSensitive: false),
    RegExp(r"je suis grok\b", caseSensitive: false),
    RegExp(r"voici la traduction", caseSensitive: false),
    // Spanish assistant drift
    RegExp(r"c[oó]mo puedo ayudarte", caseSensitive: false),
    RegExp(r"en qu[eé] puedo ayudarte", caseSensitive: false),
    RegExp(r"soy grok\b", caseSensitive: false),
    RegExp(r"aqu[ií] est[aá] la traducci[oó]n", caseSensitive: false),
    // German assistant drift
    RegExp(r"wie kann ich (?:ihnen|dir) helfen", caseSensitive: false),
    RegExp(r"wobei kann ich helfen", caseSensitive: false),
    RegExp(r"ich bin grok\b", caseSensitive: false),
    RegExp(r"hier ist die [uü]bersetzung", caseSensitive: false),
    // Italian / Portuguese assistant drift
    RegExp(r"come posso aiutar(?:ti|la)", caseSensitive: false),
    RegExp(r"como posso ajudar", caseSensitive: false),
    RegExp(r"sono grok\b|sou grok\b", caseSensitive: false),
  ];

  /// Source inputs that legitimately translate into "How are you?" / greetings.
  static final _sourceGreetingOrWellbeing = RegExp(
    r'\b(how are you|how.?s it going|what.?s up|comment allez|ça va|ca va|'
    r'wie geht|c[oó]mo est[aá]s|qu[eé] tal|come stai|come va|tudo bem|como vai|'
    r'good morning|good afternoon|good evening|guten morgen|guten tag|'
    r'guten abend|bonjour|bonsoir|buenos d[ií]as|buenas tardes|buenas noches|'
    r'buongiorno|buonasera|bom dia|boa tarde)\b',
    caseSensitive: false,
  );

  /// True when [output] should trigger one automatic strict-prompt retry.
  static bool shouldRetryStrict({
    required String output,
    required String originalInput,
    required String targetLanguage,
  }) {
    if (output.trim().isEmpty) return false;
    return looksLikeAssistantReply(output, originalInput) ||
        looksLikeMultilingualGarbage(output, targetLanguage,
            originalInput: originalInput);
  }

  /// True when [output] looks like a chatbot reply rather than a translation.
  static bool looksLikeAssistantReply(String output, String originalInput) {
    final out = output.trim();
    if (out.isEmpty) return false;

    final lower = out.toLowerCase();
    final orig = originalInput.trim().toLowerCase();

    for (final pattern in _assistantPhrases) {
      if (pattern.hasMatch(lower) && !pattern.hasMatch(orig)) {
        return true;
      }
    }

    if (_outputAddsGreetingChatNotInInput(lower, orig)) return true;

    // Input was a question like "How are you?" and model answered it instead
    // of translating ("I'm doing well, thanks!").
    final inputLooksLikeWellbeingQ = RegExp(
      r'(how are you|how.?s it going|comment allez|ça va|ca va|wie geht|'
      r'c[oó]mo est[aá]s|come stai|como vai)',
      caseSensitive: false,
    ).hasMatch(orig);
    if (inputLooksLikeWellbeingQ) {
      final answeredWellbeing = RegExp(
        r"(i'?m (doing )?(well|good|great|fine)|i am (doing )?(well|good|great|fine)|"
        r"je vais (tr[eè]s )?bien|estoy bien|mir geht es gut|sto bene)",
        caseSensitive: false,
      ).hasMatch(lower);
      if (answeredWellbeing) return true;
    }

    // Short social input answered with a long conversational reply.
    if (orig.isNotEmpty && orig.length <= 40 && out.length > orig.length * 2.5) {
      const social = [
        'hello',
        'hi',
        'hey',
        'thanks',
        'thank you',
        'bonjour',
        'salut',
        'merci',
        'hola',
        'hallo',
        'ciao',
        'how are you',
        'ça va',
        'come va',
      ];
      if (social.any((s) => orig == s || orig.startsWith('$s '))) {
        if (lower.contains('help') ||
            lower.contains('assist') ||
            lower.contains('pleasure') ||
            lower.contains('mind') ||
            lower.contains('aider') ||
            lower.contains('helfen') ||
            lower.contains('ayudar') ||
            lower.contains('?')) {
          return true;
        }
      }
    }

    return false;
  }

  /// Model replied with small-talk phrases that are not in the source utterance.
  static bool _outputAddsGreetingChatNotInInput(
      String lowerOut, String lowerOrig) {
    final sourceIsGreetingOrWellbeing =
        _sourceGreetingOrWellbeing.hasMatch(lowerOrig);

    if (!sourceIsGreetingOrWellbeing) {
      const chatPhrases = [
        'how are you',
        "how's it going",
        'hows it going',
        "what's up",
        'whats up',
        'how can i help',
        'what can i do',
        'nice to see you',
        'great to meet',
        'great to hear',
        "it's a pleasure",
      ];
      for (final phrase in chatPhrases) {
        if (lowerOut.contains(phrase) && !lowerOrig.contains(phrase)) {
          return true;
        }
      }
    }

    // Multiple questions in the output when the input had fewer → likely
    // conversational chatter ("Hello. How are you? How's it going?").
    final outQs = '?'.allMatches(lowerOut).length;
    final origQs = '?'.allMatches(lowerOrig).length;
    if (outQs >= 2 && outQs > origQs) return true;
    return false;
  }

  static bool languageNamesMatch(String a, String b) =>
      a.trim().toLowerCase() == b.trim().toLowerCase();

  static final _cjk = RegExp(r'[\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]');
  static final _cyrillic = RegExp(r'[\u0400-\u04ff]');
  static final _arabic = RegExp(r'[\u0600-\u06ff]');
  static final _devanagari = RegExp(r'[\u0900-\u097f]');

  /// True when the model mixed multiple languages or wrong scripts in one reply
  /// (e.g. "你好 ? Bonjour. Hello.").
  static bool looksLikeMultilingualGarbage(
    String output,
    String targetLanguage, {
    String originalInput = '',
  }) {
    final text = output.trim();
    if (text.length < 4) return false;

    final target = targetLanguage.toLowerCase();
    final lower = text.toLowerCase();
    final lowerOrig = originalInput.toLowerCase();

    // Wrong non-Latin script for the requested target language.
    final targetIsCjk = target.contains('chinese') ||
        target.contains('japanese') ||
        target.contains('korean');
    final targetIsCyrillic =
        target.contains('russian') || target.contains('ukrainian');
    final targetIsArabic = target.contains('arabic');
    final targetIsHindi = target.contains('hindi');

    if (!targetIsCjk && _cjk.hasMatch(text)) return true;
    if (!targetIsCyrillic && _cyrillic.hasMatch(text)) return true;
    if (!targetIsArabic && _arabic.hasMatch(text)) return true;
    if (!targetIsHindi && _devanagari.hasMatch(text)) return true;

    // Model echoed the source sentence AND appended the translation (e.g.
    // "It could be blue and white striped. 青と白のストライプかもしれない。").
    final targetIsNonLatin =
        targetIsCjk || targetIsCyrillic || targetIsArabic || targetIsHindi;
    if (targetIsNonLatin) {
      final latinWords = RegExp(r'\b[a-zA-Z]{2,}\b').allMatches(text).length;
      final hasNonLatinScript = _cjk.hasMatch(text) ||
          _cyrillic.hasMatch(text) ||
          _arabic.hasMatch(text) ||
          _devanagari.hasMatch(text);
      if (latinWords >= 5 && hasNonLatinScript) return true;
    }
    if (lowerOrig.length >= 12 &&
        lower.length >= lowerOrig.length + 12 &&
        lower.contains(lowerOrig)) {
      return true;
    }

    // Distinct Latin-script language greetings jammed together in one output
    // (e.g. "Bonjour. Hello." or "Hola. Bonjour.") when not present in input.
    var greetingLanguages = 0;
    final hasFrenchGreeting =
        RegExp(r'\b(bonjour|bonsoir|salut)\b', caseSensitive: false)
            .hasMatch(lower);
    final hasEnglishGreeting =
        RegExp(r'\b(hello|hi there|good morning)\b', caseSensitive: false)
            .hasMatch(lower);
    final hasSpanishGreeting =
        RegExp(r'\b(hola|buenos d[ií]as)\b', caseSensitive: false)
            .hasMatch(lower);
    final hasGermanGreeting =
        RegExp(r'\b(hallo|guten tag|guten morgen)\b', caseSensitive: false)
            .hasMatch(lower);

    if (hasFrenchGreeting && !lowerOrig.contains('bonjour')) greetingLanguages++;
    if (hasEnglishGreeting && !lowerOrig.contains('hello')) greetingLanguages++;
    if (hasSpanishGreeting && !lowerOrig.contains('hola')) greetingLanguages++;
    if (hasGermanGreeting && !lowerOrig.contains('hallo')) greetingLanguages++;

    if (greetingLanguages >= 2) return true;
    return false;
  }
}
