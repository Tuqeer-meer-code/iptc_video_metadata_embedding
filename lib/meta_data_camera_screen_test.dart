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
  final MetadataCameraService _cameraService = const MetadataCameraService();

  int _durationSeconds = 15;

  bool _isBusy = false;
  bool _expectsStopToWork = false;
  String? _videoPath;
  Map<String, dynamic>? _lensInfo;
  String? _errorMessage;
  String? _statusMessage;

  bool get _isIOS => Platform.isIOS;

  Future<void> _openCameraPreview() async {
    setState(() {
      _isBusy = true;
      _errorMessage = null;
      _statusMessage = 'Opening camera preview...';
    });

    try {
      final String? videoPath = await _cameraService.openCameraPreview(
        durationSeconds: _durationSeconds,
      );

      if (!mounted) return;
      setState(() {
        _videoPath = videoPath;
        _expectsStopToWork = false;
        _statusMessage = (videoPath == null || videoPath.isEmpty)
            ? 'Preview cancelled.'
            : 'Preview finished.';
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.message ?? error.code;
        _statusMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString();
        _statusMessage = null;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
        });
      }
    }
  }

  Future<void> _startRecording() async {
    setState(() {
      _isBusy = true;
      _errorMessage = null;
      _statusMessage = 'Starting recording...';
      _expectsStopToWork = true;
    });

    try {
      // This call blocks until the native camera flow completes (either by
      // reaching duration or user action), then returns the output path.
      final String videoPath = await _cameraService.startRecording(
        durationSeconds: _durationSeconds,
      );

      if (!mounted) return;
      setState(() {
        _videoPath = videoPath;
        _expectsStopToWork = false;
        _statusMessage = 'Recording finished.';
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.message ?? error.code;
        _statusMessage = null;
        _expectsStopToWork = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString();
        _statusMessage = null;
        _expectsStopToWork = false;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
        });
      }
    }
  }

  Future<void> _stopRecording() async {
    setState(() {
      _isBusy = true;
      _errorMessage = null;
      _statusMessage = 'Stopping recording...';
    });

    try {
      final String? videoPath = await _cameraService.stopRecording();

      if (!mounted) return;
      setState(() {
        if (videoPath != null && videoPath.isNotEmpty) {
          _videoPath = videoPath;
          _statusMessage = 'Recording stopped.';
        } else {
          _statusMessage = 'Stop requested.';
        }
        _expectsStopToWork = false;
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.message ?? error.code;
        _statusMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString();
        _statusMessage = null;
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
      _statusMessage = 'Loading lens info...';
    });

    try {
      final Map<String, dynamic> lensInfo = await _cameraService
          .getCameraLensInfo();

      if (!mounted) return;
      setState(() {
        _lensInfo = lensInfo;
        _statusMessage = 'Lens info loaded.';
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.message ?? error.code;
        _statusMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString();
        _statusMessage = null;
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
        _statusMessage = null;
      });
      return;
    }

    final File videoFile = File(videoPath);
    if (!await videoFile.exists()) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Captured video file was not found.';
        _statusMessage = null;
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
        _statusMessage = null;
      });
    }
  }

  Widget _buildSectionTitle(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    );
  }

  Widget _buildKeyValueRow(String label, String value) {
    return Row(
      children: <Widget>[
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(child: Text(value)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isDisabledByPlatform = !_isIOS;
    final bool isAnyActionDisabled = _isBusy || isDisabledByPlatform;
    final bool canStop = _expectsStopToWork && !isAnyActionDisabled;

    return Scaffold(
      appBar: AppBar(title: const Text('Metadata Camera')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (isDisabledByPlatform)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.info,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'This camera test harness is only supported on iOS.',
                      ),
                    ),
                  ],
                ),
              ),
            ),

          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _buildSectionTitle(context, 'Session'),
                  _buildKeyValueRow('Duration', '$_durationSeconds seconds'),
                  const SizedBox(height: 6),
                  Slider(
                    value: _durationSeconds.toDouble(),
                    min: 5,
                    max: 60,
                    divisions: 11,
                    label: '$_durationSeconds s',
                    onChanged: isAnyActionDisabled
                        ? null
                        : (double value) {
                            setState(() {
                              _durationSeconds = value.round();
                            });
                          },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: isAnyActionDisabled
                              ? null
                              : _openCameraPreview,
                          icon: const Icon(Icons.videocam),
                          label: const Text('Open native camera'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: isAnyActionDisabled
                              ? null
                              : _startRecording,
                          icon: const Icon(Icons.fiber_manual_record),
                          label: const Text('Start recording'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: canStop ? _stopRecording : null,
                          icon: const Icon(Icons.stop),
                          label: const Text('Stop recording'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: isAnyActionDisabled ? null : _loadLensInfo,
                          icon: const Icon(Icons.camera),
                          label: const Text('Get lens info'),
                        ),
                      ),
                    ],
                  ),
                  if (_isBusy) ...<Widget>[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                  ],
                ],
              ),
            ),
          ),

          if (_statusMessage != null) ...<Widget>[
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.check_circle,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(_statusMessage!)),
                  ],
                ),
              ),
            ),
          ],

          if (_videoPath != null && _videoPath!.isNotEmpty) ...<Widget>[
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _buildSectionTitle(context, 'Last Video'),
                    SelectableText(_videoPath!),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _isBusy ? null : _shareCapturedVideo,
                      icon: const Icon(Icons.ios_share),
                      label: const Text('Share captured video'),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (_lensInfo != null) ...<Widget>[
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _buildSectionTitle(context, 'Lens Info'),
                    SelectableText(_lensInfo.toString()),
                  ],
                ),
              ),
            ),
          ],
          if (_errorMessage != null) ...<Widget>[
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.error,
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
