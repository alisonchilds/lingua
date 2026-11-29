import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:just_audio/just_audio.dart';
import 'package:logger/logger.dart';

import 'grok_audio_service.dart';
import 'web_audio_helper_stub.dart'
    if (dart.library.js_interop) 'audio_player_service_web.dart';

/// Manages playback of translated audio received from Grok.
///
/// On native (iOS/Android) we accumulate the full response audio then play
/// it via just_audio using a BytesAudioSource.
///
/// On web, we use the Web Audio API via WebAudioHelper (dart:js_interop).
class AudioPlayerService {
  final Logger _log = Logger(printer: PrettyPrinter(methodCount: 0));
  final AudioPlayer _player = AudioPlayer();

  // Accumulate PCM16 delta chunks per response.
  // Stored as a list of Uint8List so each append is O(1) (pointer store).
  // Concatenated into one contiguous buffer only when playback begins.
  final List<Uint8List> _pcmChunks = [];
  bool _isBuffering = false;
  bool _isPlaying = false;

  final _playingController = StreamController<bool>.broadcast();
  Stream<bool> get playingStream => _playingController.stream;

  bool get isPlaying => _isPlaying;

  bool get hasBufferedAudio => _isBuffering && _pcmChunks.isNotEmpty;

  /// Called when the first audio delta arrives from Grok.
  void beginBuffering() {
    _pcmChunks.clear();
    _isBuffering = true;
  }

  /// Append a base64-encoded PCM16 chunk to the current response buffer.
  void appendChunk(String base64Chunk) {
    if (!_isBuffering) return;
    _pcmChunks.add(base64Decode(base64Chunk));
  }

  // The WAV bytes for the most recently assembled response, held until the
  // controller associates them with a message ID in _addMessageDirect().
  Uint8List? _pendingWav;
  Uint8List? get pendingWav => _pendingWav;
  void clearPendingWav() => _pendingWav = null;

  void _emitPlaying(bool value) {
    _isPlaying = value;
    if (!_playingController.isClosed) {
      _playingController.add(value);
    }
  }

  /// Called when `response.audio.done` is received – play the full buffer.
  Future<void> finishAndPlay() async {
    if (!_isBuffering || _pcmChunks.isEmpty) {
      _isBuffering = false;
      _pcmChunks.clear();
      // Emit playing=false even for an empty buffer so the controller's
      // playingStream listener always fires and can reset _translationInFlight.
      _emitPlaying(false);
      return;
    }
    _isBuffering = false;

    // Concatenate all chunks into one contiguous Uint8List.
    final totalLength = _pcmChunks.fold(0, (sum, c) => sum + c.length);
    final pcm = Uint8List(totalLength);
    var offset = 0;
    for (final chunk in _pcmChunks) {
      pcm.setRange(offset, offset + chunk.length, chunk);
      offset += chunk.length;
    }
    _pcmChunks.clear();

    final wav = GrokAudioService.pcm16ToWav(pcm, rate: GrokAudioService.sampleRate);
    // Cache for replay before playing — the controller picks this up when committing.
    _pendingWav = wav;

    try {
      _emitPlaying(true);
      await _playWav(wav);
    } catch (e) {
      _log.e('Playback error: $e');
    } finally {
      _emitPlaying(false);
    }
  }

  /// Play arbitrary WAV bytes — used for replay of a cached translation.
  Future<void> playWav(Uint8List wav) async {
    try {
      _emitPlaying(true);
      await _playWav(wav);
    } catch (e) {
      _log.e('Replay error: $e');
    } finally {
      _emitPlaying(false);
    }
  }

  Future<void> _playWav(Uint8List wav) async {
    if (kIsWeb) {
      final completer = Completer<void>();
      WebAudioHelper.playWav(wav, completer);
      await completer.future;
    } else {
      await _playWavNative(wav);
    }
  }

  Future<void> _playWavNative(Uint8List wav) async {
    final source = _BytesAudioSource(wav);
    await _player.setAudioSource(source);
    await _player.play();
    await _player.playerStateStream.firstWhere(
      (s) =>
          s.processingState == ProcessingState.completed ||
          s.processingState == ProcessingState.idle,
    );
  }

  Future<void> stop() async {
    final wasActive = _isPlaying || _isBuffering;
    _pcmChunks.clear();
    _isBuffering = false;
    if (kIsWeb) {
      WebAudioHelper.stop();
    } else {
      await _player.stop();
    }
    if (wasActive) {
      _emitPlaying(false);
    } else {
      _isPlaying = false;
    }
  }

  Future<void> dispose() async {
    await stop();
    await _player.dispose();
    await _playingController.close();
  }
}

// ---------------------------------------------------------------------------
// BytesAudioSource for just_audio on native
// ---------------------------------------------------------------------------
class _BytesAudioSource extends StreamAudioSource {
  _BytesAudioSource(this._bytes);
  final Uint8List _bytes;

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final s = start ?? 0;
    final e = end ?? _bytes.length;
    return StreamAudioResponse(
      sourceLength: _bytes.length,
      contentLength: e - s,
      offset: s,
      stream: Stream.value(_bytes.sublist(s, e)),
      contentType: 'audio/wav',
    );
  }
}
