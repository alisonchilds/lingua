import 'package:go_router/go_router.dart';

import '../screens/conversation_screen.dart';
import '../screens/settings_screen.dart';

class AppRouter {
  AppRouter._();

  static const pathHome = '/';
  static const pathConversation = '/conversation';
  static const pathSettings = '/settings';

  static final router = GoRouter(
    initialLocation: pathHome,
    routes: [
      GoRoute(
        path: pathHome,
        builder: (context, state) => const ConversationScreen(),
      ),
      GoRoute(
        path: pathConversation,
        builder: (context, state) => const ConversationScreen(),
      ),
      GoRoute(
        path: pathSettings,
        builder: (context, state) => const SettingsScreen(),
      ),
    ],
  );
}
