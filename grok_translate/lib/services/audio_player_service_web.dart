// Web-only implementation of WebAudioHelper.
// Uses package:web + dart:js_interop (Flutter 3.29+ / Dart 3.x).
// This file is compiled only on the web target.

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

class WebAudioHelper {
  static web.HTMLAudioElement? _activeAudio;
  static String? _activeUrl;
  static Completer<void>? _activeCompleter;

  static void playWav(Uint8List wav, Completer<void> completer) {
    // Stop any previous playback cleanly before starting a new clip.
    stop();

    // Use wav.toJS (JSUint8Array) so byteOffset/length views are always safe.
    final blobParts = [wav.toJS].toJS;
    final options = web.BlobPropertyBag(type: 'audio/wav');
    final blob = web.Blob(blobParts, options);
    final url = web.URL.createObjectURL(blob);

    final audio = web.HTMLAudioElement();
    audio.src = url;

    _activeAudio = audio;
    _activeUrl = url;
    _activeCompleter = completer;

    void cleanup() {
      if (_activeAudio == audio) {
        _activeAudio = null;
        _activeUrl = null;
        _activeCompleter = null;
      }
      web.URL.revokeObjectURL(url);
    }

    audio.addEventListener(
      'ended',
      (web.Event _) {
        cleanup();
        if (!completer.isCompleted) completer.complete();
      }.toJS,
    );

    audio.addEventListener(
      'error',
      (web.Event _) {
        cleanup();
        if (!completer.isCompleted) {
          completer.completeError('Web audio playback error');
        }
      }.toJS,
    );

    // play() returns a Promise that REJECTS when autoplay is blocked by the
    // browser (e.g. AudioContext not yet resumed after a user gesture).
    // Handle the rejection so the completer never hangs in "speaking" state.
    audio.play().toDart.then<void>(
      (_) {},
      onError: (dynamic e) {
        cleanup();
        if (!completer.isCompleted) {
          completer.completeError('Autoplay blocked: $e');
        }
      },
    );
  }

  /// Immediately stop any active HTMLAudioElement playback on web.
  static void stop() {
    final audio = _activeAudio;
    final url = _activeUrl;
    final completer = _activeCompleter;

    _activeAudio = null;
    _activeUrl = null;
    _activeCompleter = null;

    if (audio != null) {
      try {
        audio.pause();
        audio.currentTime = 0;
        audio.src = '';
      } catch (_) {}
    }
    if (url != null) {
      try {
        web.URL.revokeObjectURL(url);
      } catch (_) {}
    }
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }
}
