/// Build-time configuration injected via --dart-define.
///
/// All proxy endpoints derive from a single [proxyHost] value so there is
/// exactly one place to change when deploying your own Cloudflare Worker.
///
/// ── How to set your proxy host ───────────────────────────────────────────────
///
///   Development (uses the default value below):
///     flutter run
///
///   Custom proxy at build time:
///     flutter run  --dart-define=PROXY_HOST=your-worker.workers.dev
///     flutter build web --dart-define=PROXY_HOST=your-worker.workers.dev
///     flutter build apk --dart-define=PROXY_HOST=your-worker.workers.dev
///     flutter build ios --dart-define=PROXY_HOST=your-worker.workers.dev
/// ─────────────────────────────────────────────────────────────────────────────
class AppConfig {
  AppConfig._();

  /// Cloudflare Worker hostname — no protocol prefix, no trailing slash.
  static const String proxyHost = String.fromEnvironment(
    'PROXY_HOST',
    defaultValue: 'grok-voice-proxy.alison-ade.workers.dev',
  );

  /// WebSocket URL for the Grok Realtime API (Translator & Subtitles modes).
  static const String realtimeProxyWs = 'wss://$proxyHost';

  /// HTTPS URL for listing the user's custom (cloned) voices.
  static const String customVoicesProxyHttp = 'https://$proxyHost/custom-voices';
}
