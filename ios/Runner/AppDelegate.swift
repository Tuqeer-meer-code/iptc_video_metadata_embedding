import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private static let metadataCameraChannelName = "metadata_camera"

  private var metadataCameraViewController: MetadataCameraViewController?
  private var pendingOpenPreviewResult: FlutterResult?
  private var pendingStartRecordingResult: FlutterResult?
  private var pendingStopRecordingResult: FlutterResult?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: Self.metadataCameraChannelName,
        binaryMessenger: controller.binaryMessenger
      )

      channel.setMethodCallHandler { [weak self] call, result in
        self?.handleMetadataCameraMethodCall(call, flutterResult: result, presenter: controller)
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func handleMetadataCameraMethodCall(
    _ call: FlutterMethodCall,
    flutterResult: @escaping FlutterResult,
    presenter: FlutterViewController
  ) {
    switch call.method {
    case "openCameraPreview":
      guard pendingOpenPreviewResult == nil else {
        flutterResult(
          FlutterError(code: "BUSY", message: "Camera preview is already in progress.", details: nil)
        )
        return
      }

      let args = call.arguments as? [String: Any]
      let durationSeconds = (args?["durationSeconds"] as? NSNumber)?.doubleValue ?? 15
      presentMetadataCamera(from: presenter, durationSeconds: durationSeconds, autoStart: false) { [weak self] outcome in
        guard let self else { return }
        let resultToReturn = self.pendingOpenPreviewResult
        self.pendingOpenPreviewResult = nil

        switch outcome {
        case .success(let url):
          resultToReturn?(url.path)
        case .cancelled:
          resultToReturn?(nil)
        case .failure(let error):
          resultToReturn?(
            FlutterError(code: "PREVIEW_FAILED", message: error.localizedDescription, details: nil)
          )
        }
      }
      pendingOpenPreviewResult = flutterResult

    case "startRecording":
      guard pendingStartRecordingResult == nil else {
        flutterResult(
          FlutterError(code: "BUSY", message: "A recording request is already in progress.", details: nil)
        )
        return
      }

      let args = call.arguments as? [String: Any]
      let durationSeconds = (args?["durationSeconds"] as? NSNumber)?.doubleValue ?? 15
      presentMetadataCamera(from: presenter, durationSeconds: durationSeconds, autoStart: true) { [weak self] outcome in
        guard let self else { return }
        let resultToReturn = self.pendingStartRecordingResult
        self.pendingStartRecordingResult = nil

        switch outcome {
        case .success(let url):
          resultToReturn?(url.path)
        case .cancelled:
          resultToReturn?(
            FlutterError(code: "CANCELLED", message: "Recording was cancelled.", details: nil)
          )
        case .failure(let error):
          resultToReturn?(
            FlutterError(code: "RECORDING_FAILED", message: error.localizedDescription, details: nil)
          )
        }
      }
      pendingStartRecordingResult = flutterResult

    case "stopRecording":
      guard pendingStopRecordingResult == nil else {
        flutterResult(
          FlutterError(code: "BUSY", message: "A stop recording request is already in progress.", details: nil)
        )
        return
      }

      guard let vc = metadataCameraViewController else {
        flutterResult(
          FlutterError(code: "NO_ACTIVE_CAMERA", message: "No active camera session to stop.", details: nil)
        )
        return
      }

      if let error = vc.stopRecordingFromFlutter() {
        flutterResult(FlutterError(code: "STOP_FAILED", message: error.localizedDescription, details: nil))
        return
      }

      // Return the output path once the recorder finishes (delegate callback).
      pendingStopRecordingResult = flutterResult

    case "getCameraLensInfo":
      // If a camera VC is currently running, query it; otherwise query directly from the recorder.
      if let vc = metadataCameraViewController {
        vc.getCameraLensInfo { lensInfo in
          flutterResult(lensInfo)
        }
      } else {
        let recorder = MetadataVideoRecorder()
        recorder.getCameraLensInfo { lensInfo in
          flutterResult(lensInfo)
        }
      }

    default:
      flutterResult(FlutterMethodNotImplemented)
    }
  }

  private enum MetadataCameraOutcome {
    case success(URL)
    case cancelled
    case failure(Error)
  }

  private func presentMetadataCamera(
    from presenter: FlutterViewController,
    durationSeconds: TimeInterval,
    autoStart: Bool,
    completion: @escaping (MetadataCameraOutcome) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }

      // Ensure we only ever have one camera VC active.
      if self.metadataCameraViewController != nil {
        completion(.failure(NSError(domain: "metadata_camera", code: 1, userInfo: [
          NSLocalizedDescriptionKey: "Camera view controller is already presented."
        ])))
        return
      }

      let vc = MetadataCameraViewController(durationSeconds: durationSeconds, autoStart: autoStart)
      self.metadataCameraViewController = vc

      vc.onRecordingFinished = { [weak self] result in
        guard let self else { return }
        self.metadataCameraViewController = nil

        presenter.dismiss(animated: true)

        switch result {
        case .success(let url):
          // If this completion corresponds to open/start, return there. If a stop call is pending, satisfy it too.
          if let pendingStop = self.pendingStopRecordingResult {
            self.pendingStopRecordingResult = nil
            pendingStop(url.path)
          } else {
            completion(.success(url))
          }
        case .failure(let error):
          if let pendingStop = self.pendingStopRecordingResult {
            self.pendingStopRecordingResult = nil
            pendingStop(FlutterError(code: "RECORDING_FAILED", message: error.localizedDescription, details: nil))
          } else {
            completion(.failure(error))
          }
        }
      }

      vc.onPreviewCancelled = { [weak self] in
        guard let self else { return }
        self.metadataCameraViewController = nil
        presenter.dismiss(animated: true)
        completion(.cancelled)
      }

      presenter.present(vc, animated: true)
    }
  }
}
