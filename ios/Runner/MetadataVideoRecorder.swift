import AVFoundation
import CoreLocation
import UIKit

protocol MetadataVideoRecorderDelegate: AnyObject {
  func metadataVideoRecorder(
    _ recorder: MetadataVideoRecorder,
    didChangeRecordingState isRecording: Bool
  )
  func metadataVideoRecorder(
    _ recorder: MetadataVideoRecorder,
    didUpdateElapsedTime elapsedTime: TimeInterval
  )
}

final class MetadataVideoRecorder: NSObject {
  let captureSession = AVCaptureSession()

  weak var delegate: MetadataVideoRecorderDelegate?

  private let sessionQueue = DispatchQueue(label: "com.tms.metadataVideoRecorder.session")
  private let movieFileOutput = AVCaptureMovieFileOutput()
  private let locationManager = CLLocationManager()
  private let isoFormatter = ISO8601DateFormatter()

  private var videoDeviceInput: AVCaptureDeviceInput?
  private var audioDeviceInput: AVCaptureDeviceInput?
  private var currentLocation: CLLocation?
  private var recordingCompletion: ((Result<URL, Error>) -> Void)?
  private var recordingStartDate: Date?
  private var elapsedTimer: Timer?
  private var autoStopTimer: Timer?
  private var includeAudioInput = false

  var isRecording: Bool {
    movieFileOutput.isRecording
  }

  override init() {
    super.init()
    isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    configureLocationManager()
  }

  func setupCamera(
    position: AVCaptureDevice.Position = .back,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    requestCapturePermissions { [weak self] permissionResult in
      guard let self else { return }

      switch permissionResult {
      case .failure(let error):
        DispatchQueue.main.async {
          completion(.failure(error))
        }
      case .success(let audioAllowed):
        self.sessionQueue.async {
          do {
            self.includeAudioInput = audioAllowed
            try self.configureSession(position: position, includeAudio: audioAllowed)
            DispatchQueue.main.async {
              completion(.success(()))
            }
          } catch {
            DispatchQueue.main.async {
              completion(.failure(error))
            }
          }
        }
      }
    }
  }

  func startSession(completion: (() -> Void)? = nil) {
    sessionQueue.async { [weak self] in
      guard let self else { return }
      if !self.captureSession.isRunning {
        self.captureSession.startRunning()
      }
      DispatchQueue.main.async {
        completion?()
      }
    }
  }

  func stopSession() {
    invalidateRecordingTimers()
    sessionQueue.async { [weak self] in
      guard let self else { return }
      if self.captureSession.isRunning {
        self.captureSession.stopRunning()
      }
    }
  }

  func startRecording(
    durationSeconds: TimeInterval,
    completion: @escaping (Result<URL, Error>) -> Void
  ) {
    guard durationSeconds.isFinite, durationSeconds > 0 else {
      completion(.failure(MetadataVideoRecorderError.invalidDuration))
      return
    }

    sessionQueue.async { [weak self] in
      guard let self else { return }

      guard !self.movieFileOutput.isRecording else {
        DispatchQueue.main.async {
          completion(.failure(MetadataVideoRecorderError.recordingAlreadyActive))
        }
        return
      }

      guard let videoDevice = self.videoDeviceInput?.device else {
        DispatchQueue.main.async {
          completion(.failure(MetadataVideoRecorderError.cameraUnavailable))
        }
        return
      }

      guard let connection = self.movieFileOutput.connection(with: .video) else {
        DispatchQueue.main.async {
          completion(.failure(MetadataVideoRecorderError.videoConnectionUnavailable))
        }
        return
      }

      if connection.isVideoOrientationSupported {
        connection.videoOrientation = .portrait
      }
      if connection.isVideoStabilizationSupported {
        connection.preferredVideoStabilizationMode = .auto
      }

      do {
        let outputURL = try self.makeOutputURL()
        self.recordingCompletion = completion
        self.movieFileOutput.metadata = self.buildMetadataItems(for: videoDevice)
        self.movieFileOutput.startRecording(to: outputURL, recordingDelegate: self)
        self.startRecordingTimers(durationSeconds: durationSeconds)
      } catch {
        DispatchQueue.main.async {
          completion(.failure(error))
        }
      }
    }
  }

  func stopRecording() {
    sessionQueue.async { [weak self] in
      guard let self, self.movieFileOutput.isRecording else { return }
      self.movieFileOutput.stopRecording()
    }
  }

  func switchCamera(completion: @escaping (Result<Void, Error>) -> Void) {
    sessionQueue.async { [weak self] in
      guard let self else { return }

      guard !self.movieFileOutput.isRecording else {
        DispatchQueue.main.async {
          completion(.failure(MetadataVideoRecorderError.cannotSwitchWhileRecording))
        }
        return
      }

      let currentPosition = self.videoDeviceInput?.device.position ?? .back
      let nextPosition: AVCaptureDevice.Position = currentPosition == .back ? .front : .back

      do {
        try self.configureSession(position: nextPosition, includeAudio: self.includeAudioInput)
        DispatchQueue.main.async {
          completion(.success(()))
        }
      } catch {
        DispatchQueue.main.async {
          completion(.failure(error))
        }
      }
    }
  }

  func getCameraLensInfo(completion: @escaping ([String: Any]) -> Void) {
    sessionQueue.async { [weak self] in
      guard let self else { return }

      let device = self.videoDeviceInput?.device
      let info = device.map { self.cameraLensInfo(for: $0) } ?? [:]

      DispatchQueue.main.async {
        completion(info)
      }
    }
  }

  func focus(at devicePoint: CGPoint) {
    sessionQueue.async { [weak self] in
      guard let device = self?.videoDeviceInput?.device else { return }

      do {
        try device.lockForConfiguration()
        if device.isFocusPointOfInterestSupported {
          device.focusPointOfInterest = devicePoint
        }
        if device.isFocusModeSupported(.autoFocus) {
          device.focusMode = .autoFocus
        }
        if device.isExposurePointOfInterestSupported {
          device.exposurePointOfInterest = devicePoint
        }
        if device.isExposureModeSupported(.continuousAutoExposure) {
          device.exposureMode = .continuousAutoExposure
        }
        device.unlockForConfiguration()
      } catch {
        return
      }
    }
  }

  func setZoomFactor(_ zoomFactor: CGFloat, completion: ((CGFloat) -> Void)? = nil) {
    sessionQueue.async { [weak self] in
      guard let device = self?.videoDeviceInput?.device else { return }

      let clampedZoomFactor = min(
        max(zoomFactor, device.minAvailableVideoZoomFactor),
        device.maxAvailableVideoZoomFactor
      )

      do {
        try device.lockForConfiguration()
        device.videoZoomFactor = clampedZoomFactor
        device.unlockForConfiguration()
        DispatchQueue.main.async {
          completion?(clampedZoomFactor)
        }
      } catch {
        return
      }
    }
  }

  func currentZoomFactor(completion: @escaping (CGFloat) -> Void) {
    sessionQueue.async { [weak self] in
      let zoomFactor = self?.videoDeviceInput?.device.videoZoomFactor ?? 1
      DispatchQueue.main.async {
        completion(zoomFactor)
      }
    }
  }

  func toggleTorch(completion: @escaping (Result<Bool, Error>) -> Void) {
    sessionQueue.async { [weak self] in
      guard let device = self?.videoDeviceInput?.device, device.hasTorch else {
        DispatchQueue.main.async {
          completion(.failure(MetadataVideoRecorderError.torchUnavailable))
        }
        return
      }

      do {
        try device.lockForConfiguration()
        let shouldEnableTorch = device.torchMode != .on
        if shouldEnableTorch {
          try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
        } else {
          device.torchMode = .off
        }
        device.unlockForConfiguration()
        DispatchQueue.main.async {
          completion(.success(shouldEnableTorch))
        }
      } catch {
        DispatchQueue.main.async {
          completion(.failure(error))
        }
      }
    }
  }

  func isTorchAvailable(completion: @escaping (Bool) -> Void) {
    sessionQueue.async { [weak self] in
      let isAvailable = self?.videoDeviceInput?.device.hasTorch ?? false
      DispatchQueue.main.async {
        completion(isAvailable)
      }
    }
  }

  private func configureLocationManager() {
    locationManager.delegate = self
    locationManager.desiredAccuracy = kCLLocationAccuracyBest

    switch locationManager.authorizationStatus {
    case .authorizedAlways, .authorizedWhenInUse:
      locationManager.startUpdatingLocation()
    case .notDetermined:
      locationManager.requestWhenInUseAuthorization()
    case .denied, .restricted:
      break
    @unknown default:
      break
    }
  }

  private func requestCapturePermissions(
    completion: @escaping (Result<Bool, Error>) -> Void
  ) {
    let videoStatus = AVCaptureDevice.authorizationStatus(for: .video)

    switch videoStatus {
    case .authorized:
      requestAudioPermission(completion: completion)
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
        guard granted else {
          completion(.failure(MetadataVideoRecorderError.cameraPermissionDenied))
          return
        }
        self?.requestAudioPermission(completion: completion)
      }
    case .denied, .restricted:
      completion(.failure(MetadataVideoRecorderError.cameraPermissionDenied))
    @unknown default:
      completion(.failure(MetadataVideoRecorderError.cameraPermissionDenied))
    }
  }

  private func requestAudioPermission(
    completion: @escaping (Result<Bool, Error>) -> Void
  ) {
    let audioStatus = AVCaptureDevice.authorizationStatus(for: .audio)

    switch audioStatus {
    case .authorized:
      completion(.success(true))
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .audio) { granted in
        completion(.success(granted))
      }
    case .denied, .restricted:
      completion(.success(false))
    @unknown default:
      completion(.success(false))
    }
  }

  private func configureSession(
    position: AVCaptureDevice.Position,
    includeAudio: Bool
  ) throws {
    captureSession.beginConfiguration()
    defer {
      captureSession.commitConfiguration()
    }

    if captureSession.canSetSessionPreset(.high) {
      captureSession.sessionPreset = .high
    }

    if let videoDeviceInput {
      captureSession.removeInput(videoDeviceInput)
      self.videoDeviceInput = nil
    }

    let videoDevice = try cameraDevice(position: position)
    let newVideoInput = try AVCaptureDeviceInput(device: videoDevice)

    guard captureSession.canAddInput(newVideoInput) else {
      throw MetadataVideoRecorderError.cannotAddVideoInput
    }
    captureSession.addInput(newVideoInput)
    videoDeviceInput = newVideoInput

    if includeAudio, audioDeviceInput == nil,
      let audioDevice = AVCaptureDevice.default(for: .audio)
    {
      let newAudioInput = try AVCaptureDeviceInput(device: audioDevice)
      if captureSession.canAddInput(newAudioInput) {
        captureSession.addInput(newAudioInput)
        audioDeviceInput = newAudioInput
      }
    }

    if !captureSession.outputs.contains(where: { $0 === movieFileOutput }) {
      guard captureSession.canAddOutput(movieFileOutput) else {
        throw MetadataVideoRecorderError.cannotAddMovieOutput
      }
      captureSession.addOutput(movieFileOutput)
    }

    configureMovieOutputConnection()
  }

  private func cameraDevice(position: AVCaptureDevice.Position) throws -> AVCaptureDevice {
    let discoverySession = AVCaptureDevice.DiscoverySession(
      deviceTypes: [
        .builtInTripleCamera,
        .builtInDualWideCamera,
        .builtInDualCamera,
        .builtInWideAngleCamera,
        .builtInUltraWideCamera,
        .builtInTelephotoCamera,
      ],
      mediaType: .video,
      position: position
    )

    if let device = discoverySession.devices.first {
      return device
    }

    if let fallbackDevice = AVCaptureDevice.default(
      .builtInWideAngleCamera,
      for: .video,
      position: position
    ) {
      return fallbackDevice
    }

    throw MetadataVideoRecorderError.cameraUnavailable
  }

  private func configureMovieOutputConnection() {
    guard let connection = movieFileOutput.connection(with: .video) else { return }

    if connection.isVideoOrientationSupported {
      connection.videoOrientation = .portrait
    }

    if connection.isVideoStabilizationSupported {
      connection.preferredVideoStabilizationMode = .auto
    }
  }

  private func startRecordingTimers(durationSeconds: TimeInterval) {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }

      self.invalidateRecordingTimers()
      self.recordingStartDate = Date()
      self.delegate?.metadataVideoRecorder(self, didChangeRecordingState: true)
      self.delegate?.metadataVideoRecorder(self, didUpdateElapsedTime: 0)

      let elapsedTimer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
        guard let self, let startDate = self.recordingStartDate else { return }
        self.delegate?.metadataVideoRecorder(
          self,
          didUpdateElapsedTime: Date().timeIntervalSince(startDate)
        )
      }
      RunLoop.main.add(elapsedTimer, forMode: .common)
      self.elapsedTimer = elapsedTimer

      let autoStopTimer = Timer(timeInterval: durationSeconds, repeats: false) { [weak self] _ in
        self?.stopRecording()
      }
      RunLoop.main.add(autoStopTimer, forMode: .common)
      self.autoStopTimer = autoStopTimer
    }
  }

  private func invalidateRecordingTimers() {
    DispatchQueue.main.async { [weak self] in
      self?.elapsedTimer?.invalidate()
      self?.elapsedTimer = nil
      self?.autoStopTimer?.invalidate()
      self?.autoStopTimer = nil
      self?.recordingStartDate = nil
    }
  }

  private func makeOutputURL() throws -> URL {
    let directoryURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("MetadataVideos", isDirectory: true)

    try FileManager.default.createDirectory(
      at: directoryURL,
      withIntermediateDirectories: true
    )

    guard FileManager.default.isWritableFile(atPath: directoryURL.path) else {
      throw MetadataVideoRecorderError.outputDirectoryUnavailable
    }

    let fileName = "metadata_video_\(UUID().uuidString).mov"
    let outputURL = directoryURL.appendingPathComponent(fileName)

    if FileManager.default.fileExists(atPath: outputURL.path) {
      try FileManager.default.removeItem(at: outputURL)
    }

    return outputURL
  }

  private func buildMetadataItems(for device: AVCaptureDevice) -> [AVMetadataItem] {
    var items: [AVMetadataItem] = [
      quickTimeMetadataItem(key: "com.apple.quicktime.make", value: "Apple"),
      quickTimeMetadataItem(key: "com.apple.quicktime.model", value: UIDevice.current.model),
      quickTimeMetadataItem(
        key: "com.apple.quicktime.software",
        value: "iOS \(UIDevice.current.systemVersion)"
      ),
      quickTimeMetadataItem(
        key: "com.apple.quicktime.creationdate",
        value: isoFormatter.string(from: Date())
      ),
      quickTimeMetadataItem(
        key: "com.apple.quicktime.camera.lens_model",
        value: device.localizedName
      ),
      quickTimeMetadataItem(
        key: "com.apple.quicktime.camera.lens_iris_f_number",
        value: "Unknown"
      ),
    ]

    if let locationISO6709 = currentLocation.flatMap(makeISO6709String) {
      items.append(
        quickTimeMetadataItem(
          key: "com.apple.quicktime.location.ISO6709",
          value: locationISO6709
        )
      )
    }

    return items
  }

  private func quickTimeMetadataItem(key: String, value: String) -> AVMetadataItem {
    let item = AVMutableMetadataItem()
    item.keySpace = .quickTimeMetadata
    item.key = key as NSString
    item.value = value as NSString
    return item.copy() as? AVMetadataItem ?? item
  }

  private func makeISO6709String(from location: CLLocation) -> String? {
    guard CLLocationCoordinate2DIsValid(location.coordinate) else { return nil }

    let altitude = location.verticalAccuracy >= 0 ? location.altitude : 0
    return String(
      format: "%+.6f%+.6f%+.0f/",
      locale: Locale(identifier: "en_US_POSIX"),
      location.coordinate.latitude,
      location.coordinate.longitude,
      altitude
    )
  }

  private func cameraLensInfo(for device: AVCaptureDevice) -> [String: Any] {
    let format = device.activeFormat
    let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
    let exposureSeconds = CMTimeGetSeconds(device.exposureDuration)
    let frameRateRanges = format.videoSupportedFrameRateRanges
    let maxFrameRate = frameRateRanges.map(\.maxFrameRate).max() ?? 0
    let minFrameRate = frameRateRanges.map(\.minFrameRate).min() ?? 0

    return [
      "localizedName": device.localizedName,
      "deviceType": device.deviceType.rawValue,
      "position": positionName(device.position),
      "activeFormat": [
        "width": Int(dimensions.width),
        "height": Int(dimensions.height),
        "mediaSubType": fourCharacterCodeString(
          CMFormatDescriptionGetMediaSubType(format.formatDescription)
        ),
        "minFrameRate": minFrameRate,
        "maxFrameRate": maxFrameRate,
      ],
      "videoFieldOfView": Double(format.videoFieldOfView),
      "lensPosition": Double(device.lensPosition),
      "videoZoomFactor": Double(device.videoZoomFactor),
      "minAvailableVideoZoomFactor": Double(device.minAvailableVideoZoomFactor),
      "maxAvailableVideoZoomFactor": Double(device.maxAvailableVideoZoomFactor),
      "iso": Double(device.iso),
      "exposureDuration": exposureSeconds.isFinite ? exposureSeconds : 0,
      "cameraLensModel": device.localizedName,
      "cameraLensIrisFNumber": "Unknown",
      "hasTorch": device.hasTorch,
    ]
  }

  private func positionName(_ position: AVCaptureDevice.Position) -> String {
    switch position {
    case .front:
      return "front"
    case .back:
      return "back"
    case .unspecified:
      return "unspecified"
    @unknown default:
      return "unknown"
    }
  }

  private func fourCharacterCodeString(_ code: FourCharCode) -> String {
    let bytes: [UInt8] = [
      UInt8((code >> 24) & 0xff),
      UInt8((code >> 16) & 0xff),
      UInt8((code >> 8) & 0xff),
      UInt8(code & 0xff),
    ]
    return String(bytes: bytes, encoding: .ascii) ?? String(code)
  }
}

extension MetadataVideoRecorder: AVCaptureFileOutputRecordingDelegate {
  func fileOutput(
    _ output: AVCaptureFileOutput,
    didFinishRecordingTo outputFileURL: URL,
    from connections: [AVCaptureConnection],
    error: Error?
  ) {
    invalidateRecordingTimers()

    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.delegate?.metadataVideoRecorder(self, didChangeRecordingState: false)
      self.delegate?.metadataVideoRecorder(self, didUpdateElapsedTime: 0)
    }

    sessionQueue.async { [weak self] in
      guard let self else { return }
      let completion = self.recordingCompletion
      self.recordingCompletion = nil

      if let nsError = error as NSError? {
        let finishedSuccessfully =
          nsError.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? false
        if !finishedSuccessfully {
          DispatchQueue.main.async {
            completion?(.failure(nsError))
          }
          return
        }
      }

      guard FileManager.default.fileExists(atPath: outputFileURL.path) else {
        DispatchQueue.main.async {
          completion?(.failure(MetadataVideoRecorderError.outputFileMissing))
        }
        return
      }

      DispatchQueue.main.async {
        completion?(.success(outputFileURL))
      }
    }
  }
}

extension MetadataVideoRecorder: CLLocationManagerDelegate {
  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    switch manager.authorizationStatus {
    case .authorizedAlways, .authorizedWhenInUse:
      manager.startUpdatingLocation()
    case .denied, .restricted:
      currentLocation = nil
      manager.stopUpdatingLocation()
    case .notDetermined:
      break
    @unknown default:
      break
    }
  }

  func locationManager(
    _ manager: CLLocationManager,
    didUpdateLocations locations: [CLLocation]
  ) {
    currentLocation = locations.last
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    currentLocation = nil
  }
}

enum MetadataVideoRecorderError: LocalizedError {
  case cameraPermissionDenied
  case cameraUnavailable
  case cannotAddVideoInput
  case cannotAddMovieOutput
  case cannotSwitchWhileRecording
  case invalidDuration
  case outputDirectoryUnavailable
  case outputFileMissing
  case recordingAlreadyActive
  case torchUnavailable
  case videoConnectionUnavailable

  var errorDescription: String? {
    switch self {
    case .cameraPermissionDenied:
      return "Camera permission is required to record video."
    case .cameraUnavailable:
      return "No compatible camera is available."
    case .cannotAddVideoInput:
      return "Unable to add the camera input to the capture session."
    case .cannotAddMovieOutput:
      return "Unable to add the movie output to the capture session."
    case .cannotSwitchWhileRecording:
      return "Camera cannot be switched while recording."
    case .invalidDuration:
      return "Recording duration must be greater than zero seconds."
    case .outputDirectoryUnavailable:
      return "Unable to create a writable video output directory."
    case .outputFileMissing:
      return "Recording finished but no output file was created."
    case .recordingAlreadyActive:
      return "A recording is already active."
    case .torchUnavailable:
      return "Torch is not available for the current camera."
    case .videoConnectionUnavailable:
      return "Video output connection is unavailable."
    }
  }
}
