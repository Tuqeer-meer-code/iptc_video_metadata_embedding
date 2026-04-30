# iptc_video_metadata_embedding

Flutter + iOS (Swift) prototype for recording videos with camera/lens metadata
and returning the captured file path back to Flutter.

This repo contains:

- Flutter UI test harness: `MetadataCameraTestScreen`
- Flutter <-> iOS bridge: `MetadataCameraService` (method channel: `metadata_camera`)
- Native camera/recording implementation (iOS/Swift): `MetadataCameraViewController`,
  `MetadataVideoRecorder`

## Platform Support

- iOS: supported
- Android / others: not implemented (calls will throw `UnsupportedError`)

## Run

1. Ensure you are on macOS with Xcode installed.
2. Fetch dependencies:

```bash
flutter pub get
```

3. Run on an iOS simulator or device:

```bash
flutter run -d ios
```

The app currently boots directly into the metadata camera test harness UI.

## iOS Permissions

iOS requires usage strings in `Info.plist` for camera/microphone access. This
repo sets:

- `NSCameraUsageDescription`
- `NSMicrophoneUsageDescription`

If you change the capture features (photo library export, etc.) you may need to
add additional permission keys.

## Native Bridge API

Flutter calls into iOS via `MethodChannel('metadata_camera')`:

- `openCameraPreview({ durationSeconds }) -> String?` (returns output path or `null` if cancelled)
- `startRecording({ durationSeconds }) -> String` (returns output path)
- `stopRecording() -> String?`
- `getCameraLensInfo() -> Map<String, dynamic>`

Channel registration lives in `ios/Runner/AppDelegate.swift`.

## Notes / Troubleshooting

- If the camera UI presents but recording fails, check iOS permissions in
  Settings and confirm the `Info.plist` usage strings are present.
- If Flutter throws `MissingPluginException`, ensure the iOS project is built
  after changes to `AppDelegate.swift` (clean/build in Xcode or rerun `flutter run`).
