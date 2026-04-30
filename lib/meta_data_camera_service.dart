import 'dart:io' show Platform;

import 'package:flutter/services.dart';

class MetadataCameraService {
  static const MethodChannel _channel = MethodChannel('metadata_camera');

  const MetadataCameraService();

  Future<String?> openCameraPreview({required int durationSeconds}) async {
    _validateDuration(durationSeconds);
    _ensureIOS();

    return _channel.invokeMethod<String>('openCameraPreview', <String, dynamic>{
      'durationSeconds': durationSeconds,
    });
  }

  Future<String> startRecording({required int durationSeconds}) async {
    _validateDuration(durationSeconds);
    _ensureIOS();

    final String? outputPath = await _channel.invokeMethod<String>(
      'startRecording',
      <String, dynamic>{'durationSeconds': durationSeconds},
    );

    if (outputPath == null || outputPath.isEmpty) {
      throw PlatformException(
        code: 'EMPTY_OUTPUT_PATH',
        message: 'iOS returned an empty video output path.',
      );
    }

    return outputPath;
  }

  Future<String?> stopRecording() {
    _ensureIOS();
    return _channel.invokeMethod<String>('stopRecording');
  }

  Future<Map<String, dynamic>> getCameraLensInfo() async {
    _ensureIOS();

    final Map<Object?, Object?>? result = await _channel.invokeMapMethod(
      'getCameraLensInfo',
    );

    if (result == null) {
      return <String, dynamic>{};
    }

    return _normalizeMap(result);
  }

  void _ensureIOS() {
    if (!Platform.isIOS) {
      throw UnsupportedError(
        'Metadata camera recording is only supported on iOS.',
      );
    }
  }

  void _validateDuration(int durationSeconds) {
    if (durationSeconds <= 0) {
      throw ArgumentError.value(
        durationSeconds,
        'durationSeconds',
        'Duration must be greater than zero.',
      );
    }
  }

  Map<String, dynamic> _normalizeMap(Map<Object?, Object?> value) {
    return value.map((Object? key, Object? childValue) {
      final String normalizedKey = key?.toString() ?? '';
      if (childValue is Map<Object?, Object?>) {
        return MapEntry<String, dynamic>(
          normalizedKey,
          _normalizeMap(childValue),
        );
      }
      return MapEntry<String, dynamic>(normalizedKey, childValue);
    });
  }
}
