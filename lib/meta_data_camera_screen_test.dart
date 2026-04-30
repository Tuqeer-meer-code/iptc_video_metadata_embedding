import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iptc_video_metadata_embedding/meta_data_camera_service.dart';
import 'package:share_plus/share_plus.dart';

class MetadataCameraTestScreen extends StatefulWidget {
  const MetadataCameraTestScreen({super.key});

  @override
  State<MetadataCameraTestScreen> createState() =>
      _MetadataCameraTestScreenState();
}

class _MetadataCameraTestScreenState extends State<MetadataCameraTestScreen> {
  static const int _durationSeconds = 15;

  final MetadataCameraService _cameraService = const MetadataCameraService();

  bool _isBusy = false;
  String? _videoPath;
  Map<String, dynamic>? _lensInfo;
  String? _errorMessage;

  Future<void> _openCameraPreview() async {
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    try {
      final String? videoPath = await _cameraService.openCameraPreview(
        durationSeconds: _durationSeconds,
      );

      if (!mounted) return;
      setState(() {
        _videoPath = videoPath;
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.message ?? error.code;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
        });
      }
    }
  }

  Future<void> _loadLensInfo() async {
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    try {
      final Map<String, dynamic> lensInfo = await _cameraService
          .getCameraLensInfo();

      if (!mounted) return;
      setState(() {
        _lensInfo = lensInfo;
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.message ?? error.code;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
        });
      }
    }
  }

  Future<void> _shareCapturedVideo() async {
    final String? videoPath = _videoPath;
    if (videoPath == null || videoPath.isEmpty) {
      setState(() {
        _errorMessage = 'No captured video is available to share.';
      });
      return;
    }

    final File videoFile = File(videoPath);
    if (!await videoFile.exists()) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Captured video file was not found.';
      });
      return;
    }

    try {
      await SharePlus.instance.share(
        ShareParams(files: <XFile>[XFile(videoPath)], text: 'Recorded video'),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Metadata Camera')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          FilledButton.icon(
            onPressed: _isBusy ? null : _openCameraPreview,
            icon: const Icon(Icons.videocam),
            label: const Text('Open native camera'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _isBusy ? null : _loadLensInfo,
            icon: const Icon(Icons.camera),
            label: const Text('Get lens info'),
          ),
          if (_isBusy) ...<Widget>[
            const SizedBox(height: 24),
            const Center(child: CircularProgressIndicator()),
          ],
          if (_videoPath != null && _videoPath!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 24),
            Text('Video path', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SelectableText(_videoPath!),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _isBusy ? null : _shareCapturedVideo,
              icon: const Icon(Icons.ios_share),
              label: const Text('Share captured video'),
            ),
          ],
          if (_lensInfo != null) ...<Widget>[
            const SizedBox(height: 24),
            Text('Lens info', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SelectableText(_lensInfo.toString()),
          ],
          if (_errorMessage != null) ...<Widget>[
            const SizedBox(height: 24),
            Text(
              _errorMessage!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    );
  }
}
