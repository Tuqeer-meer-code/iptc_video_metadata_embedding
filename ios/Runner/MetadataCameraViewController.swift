import AVFoundation
import UIKit

final class MetadataCameraViewController: UIViewController {
  var onRecordingFinished: ((Result<URL, Error>) -> Void)?
  var onPreviewCancelled: (() -> Void)?

  private let recorder = MetadataVideoRecorder()
  private let durationSeconds: TimeInterval
  private let shouldAutoStart: Bool

  private let previewLayer: AVCaptureVideoPreviewLayer
  private let overlayView = UIView()
  private let closeButton = UIButton(type: .system)
  private let flashButton = UIButton(type: .system)
  private let switchCameraButton = UIButton(type: .system)
  private let timerLabel = UILabel()
  private let redDotView = UIView()
  private let zoomStackView = UIStackView()
  private let modeLabel = UILabel()
  private let recordButton = UIButton(type: .custom)
  private let recordButtonInnerView = UIView()
  private let loadingIndicator = UIActivityIndicatorView(style: .large)
  private let focusIndicatorView = UIView()

  private var recordButtonInnerWidthConstraint: NSLayoutConstraint?
  private var recordButtonInnerHeightConstraint: NSLayoutConstraint?
  private var hasCompletedFlow = false
  private var isCameraReady = false
  private var isStartingRecording = false
  private var isTorchEnabled = false
  private var pinchStartZoomFactor: CGFloat = 1
  private var selectedZoomFactor: CGFloat = 1

  init(durationSeconds: TimeInterval, autoStart: Bool = false) {
    self.durationSeconds = durationSeconds
    self.shouldAutoStart = autoStart
    self.previewLayer = AVCaptureVideoPreviewLayer(session: recorder.captureSession)
    super.init(nibName: nil, bundle: nil)
    modalPresentationStyle = .fullScreen
  }

  required init?(coder: NSCoder) {
    nil
  }

  override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
    .portrait
  }

  override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation {
    .portrait
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    recorder.delegate = self

    configurePreviewLayer()
    configureOverlay()
    configureGestures()
    setupCamera()
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    previewLayer.frame = view.bounds

    if let connection = previewLayer.connection, connection.isVideoOrientationSupported {
      connection.videoOrientation = .portrait
    }

    recordButton.layer.cornerRadius = recordButton.bounds.width / 2
    recordButtonInnerView.layer.cornerRadius = recorder.isRecording ? 7 : 29
  }

  func startRecordingFromFlutter(durationSeconds: TimeInterval) -> Error? {
    guard isCameraReady else {
      return MetadataCameraViewControllerError.cameraNotReady
    }

    guard !recorder.isRecording else {
      return MetadataVideoRecorderError.recordingAlreadyActive
    }

    beginRecording(durationSeconds: durationSeconds)
    return nil
  }

  func stopRecordingFromFlutter() -> Error? {
    guard recorder.isRecording else {
      return MetadataCameraViewControllerError.recordingNotActive
    }

    recorder.stopRecording()
    return nil
  }

  func getCameraLensInfo(completion: @escaping ([String: Any]) -> Void) {
    recorder.getCameraLensInfo(completion: completion)
  }

  private func configurePreviewLayer() {
    previewLayer.videoGravity = .resizeAspectFill
    view.layer.insertSublayer(previewLayer, at: 0)
  }

  private func configureOverlay() {
    overlayView.translatesAutoresizingMaskIntoConstraints = false
    overlayView.backgroundColor = .clear
    view.addSubview(overlayView)

    NSLayoutConstraint.activate([
      overlayView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      overlayView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      overlayView.topAnchor.constraint(equalTo: view.topAnchor),
      overlayView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])

    configureTopControls()
    configureTimer()
    configureBottomControls()
    configureZoomControls()
    configureLoadingIndicator()
    configureFocusIndicator()
    updateRecordingUI(isRecording: false)
  }

  private func configureTopControls() {
    closeButton.translatesAutoresizingMaskIntoConstraints = false
    closeButton.tintColor = .white
    closeButton.backgroundColor = UIColor.black.withAlphaComponent(0.35)
    closeButton.layer.cornerRadius = 22
    closeButton.setImage(UIImage(systemName: "xmark"), for: .normal)
    closeButton.addTarget(self, action: #selector(closeButtonTapped), for: .touchUpInside)
    overlayView.addSubview(closeButton)

    flashButton.translatesAutoresizingMaskIntoConstraints = false
    flashButton.tintColor = .white
    flashButton.backgroundColor = UIColor.black.withAlphaComponent(0.35)
    flashButton.layer.cornerRadius = 22
    flashButton.setImage(UIImage(systemName: "bolt.slash.fill"), for: .normal)
    flashButton.addTarget(self, action: #selector(flashButtonTapped), for: .touchUpInside)
    overlayView.addSubview(flashButton)

    switchCameraButton.translatesAutoresizingMaskIntoConstraints = false
    switchCameraButton.tintColor = .white
    switchCameraButton.backgroundColor = UIColor.black.withAlphaComponent(0.35)
    switchCameraButton.layer.cornerRadius = 22
    switchCameraButton.setImage(UIImage(systemName: "camera.rotate"), for: .normal)
    switchCameraButton.setTitle(switchCameraButton.image(for: .normal) == nil ? "Flip" : nil, for: .normal)
    switchCameraButton.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
    switchCameraButton.addTarget(
      self,
      action: #selector(switchCameraButtonTapped),
      for: .touchUpInside
    )
    overlayView.addSubview(switchCameraButton)

    NSLayoutConstraint.activate([
      closeButton.leadingAnchor.constraint(equalTo: overlayView.safeAreaLayoutGuide.leadingAnchor, constant: 18),
      closeButton.topAnchor.constraint(equalTo: overlayView.safeAreaLayoutGuide.topAnchor, constant: 12),
      closeButton.widthAnchor.constraint(equalToConstant: 44),
      closeButton.heightAnchor.constraint(equalToConstant: 44),

      switchCameraButton.trailingAnchor.constraint(
        equalTo: overlayView.safeAreaLayoutGuide.trailingAnchor,
        constant: -18
      ),
      switchCameraButton.topAnchor.constraint(equalTo: closeButton.topAnchor),
      switchCameraButton.widthAnchor.constraint(equalToConstant: 44),
      switchCameraButton.heightAnchor.constraint(equalToConstant: 44),

      flashButton.trailingAnchor.constraint(equalTo: switchCameraButton.leadingAnchor, constant: -12),
      flashButton.topAnchor.constraint(equalTo: closeButton.topAnchor),
      flashButton.widthAnchor.constraint(equalToConstant: 44),
      flashButton.heightAnchor.constraint(equalToConstant: 44),
    ])
  }

  private func configureTimer() {
    redDotView.translatesAutoresizingMaskIntoConstraints = false
    redDotView.backgroundColor = .systemRed
    redDotView.layer.cornerRadius = 4

    timerLabel.translatesAutoresizingMaskIntoConstraints = false
    timerLabel.textColor = .white
    timerLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
    timerLabel.textAlignment = .center
    timerLabel.text = "00:00"

    let timerContainer = UIStackView(arrangedSubviews: [redDotView, timerLabel])
    timerContainer.translatesAutoresizingMaskIntoConstraints = false
    timerContainer.axis = .horizontal
    timerContainer.alignment = .center
    timerContainer.spacing = 8
    timerContainer.backgroundColor = UIColor.black.withAlphaComponent(0.35)
    timerContainer.layer.cornerRadius = 18
    timerContainer.layoutMargins = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
    timerContainer.isLayoutMarginsRelativeArrangement = true
    overlayView.addSubview(timerContainer)

    NSLayoutConstraint.activate([
      timerContainer.centerXAnchor.constraint(equalTo: overlayView.centerXAnchor),
      timerContainer.topAnchor.constraint(equalTo: overlayView.safeAreaLayoutGuide.topAnchor, constant: 16),
      redDotView.widthAnchor.constraint(equalToConstant: 8),
      redDotView.heightAnchor.constraint(equalToConstant: 8),
      timerLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 56),
    ])
  }

  private func configureZoomControls() {
    zoomStackView.translatesAutoresizingMaskIntoConstraints = false
    zoomStackView.axis = .horizontal
    zoomStackView.alignment = .center
    zoomStackView.distribution = .fillEqually
    zoomStackView.spacing = 10

    [0.5, 1.0, 2.0].forEach { zoomFactor in
      let button = UIButton(type: .system)
      button.translatesAutoresizingMaskIntoConstraints = false
      button.tag = Int(zoomFactor * 10)
      button.setTitle(zoomTitle(for: CGFloat(zoomFactor)), for: .normal)
      button.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .bold)
      button.layer.cornerRadius = 16
      button.addTarget(self, action: #selector(zoomButtonTapped(_:)), for: .touchUpInside)
      zoomStackView.addArrangedSubview(button)
      button.widthAnchor.constraint(equalToConstant: 52).isActive = true
      button.heightAnchor.constraint(equalToConstant: 32).isActive = true
    }

    overlayView.addSubview(zoomStackView)

    NSLayoutConstraint.activate([
      zoomStackView.centerXAnchor.constraint(equalTo: overlayView.centerXAnchor),
      zoomStackView.bottomAnchor.constraint(equalTo: modeLabel.topAnchor, constant: -18),
    ])

    updateZoomButtonSelection(selectedZoomFactor: selectedZoomFactor)
  }

  private func configureBottomControls() {
    modeLabel.translatesAutoresizingMaskIntoConstraints = false
    modeLabel.text = "VIDEO"
    modeLabel.textColor = UIColor(red: 1.0, green: 0.82, blue: 0.2, alpha: 1.0)
    modeLabel.font = UIFont.systemFont(ofSize: 13, weight: .bold)
    modeLabel.textAlignment = .center
    overlayView.addSubview(modeLabel)

    recordButton.translatesAutoresizingMaskIntoConstraints = false
    recordButton.backgroundColor = UIColor.white.withAlphaComponent(0.08)
    recordButton.layer.borderColor = UIColor.white.cgColor
    recordButton.layer.borderWidth = 4
    recordButton.addTarget(self, action: #selector(recordButtonTapped), for: .touchUpInside)
    overlayView.addSubview(recordButton)

    recordButtonInnerView.translatesAutoresizingMaskIntoConstraints = false
    recordButtonInnerView.backgroundColor = .systemRed
    recordButtonInnerView.isUserInteractionEnabled = false
    recordButton.addSubview(recordButtonInnerView)

    recordButtonInnerWidthConstraint = recordButtonInnerView.widthAnchor.constraint(equalToConstant: 58)
    recordButtonInnerHeightConstraint = recordButtonInnerView.heightAnchor.constraint(equalToConstant: 58)
    recordButtonInnerWidthConstraint?.isActive = true
    recordButtonInnerHeightConstraint?.isActive = true

    NSLayoutConstraint.activate([
      recordButton.centerXAnchor.constraint(equalTo: overlayView.centerXAnchor),
      recordButton.bottomAnchor.constraint(equalTo: overlayView.safeAreaLayoutGuide.bottomAnchor, constant: -28),
      recordButton.widthAnchor.constraint(equalToConstant: 78),
      recordButton.heightAnchor.constraint(equalToConstant: 78),

      recordButtonInnerView.centerXAnchor.constraint(equalTo: recordButton.centerXAnchor),
      recordButtonInnerView.centerYAnchor.constraint(equalTo: recordButton.centerYAnchor),

      modeLabel.centerXAnchor.constraint(equalTo: overlayView.centerXAnchor),
      modeLabel.bottomAnchor.constraint(equalTo: recordButton.topAnchor, constant: -18),
    ])
  }

  private func configureLoadingIndicator() {
    loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
    loadingIndicator.color = .white
    loadingIndicator.startAnimating()
    overlayView.addSubview(loadingIndicator)

    NSLayoutConstraint.activate([
      loadingIndicator.centerXAnchor.constraint(equalTo: overlayView.centerXAnchor),
      loadingIndicator.centerYAnchor.constraint(equalTo: overlayView.centerYAnchor),
    ])
  }

  private func configureFocusIndicator() {
    focusIndicatorView.frame = CGRect(x: 0, y: 0, width: 82, height: 82)
    focusIndicatorView.layer.borderColor = UIColor.systemYellow.cgColor
    focusIndicatorView.layer.borderWidth = 1.5
    focusIndicatorView.alpha = 0
    overlayView.addSubview(focusIndicatorView)
  }

  private func configureGestures() {
    let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleFocusTap(_:)))
    overlayView.addGestureRecognizer(tapGesture)

    let pinchGesture = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
    overlayView.addGestureRecognizer(pinchGesture)
  }

  private func setupCamera() {
    setControlsEnabled(false)
    recorder.setupCamera(position: .back) { [weak self] result in
      guard let self else { return }

      switch result {
      case .success:
        self.recorder.startSession { [weak self] in
          guard let self else { return }
          self.isCameraReady = true
          self.loadingIndicator.stopAnimating()
          self.setControlsEnabled(true)
          self.refreshTorchAvailability()

          if self.shouldAutoStart {
            self.beginRecording(durationSeconds: self.durationSeconds)
          }
        }
      case .failure(let error):
        self.loadingIndicator.stopAnimating()
        self.completeFlow(with: .failure(error))
      }
    }
  }

  private func beginRecording(durationSeconds: TimeInterval) {
    guard !isStartingRecording else { return }

    guard isCameraReady else {
      completeFlow(with: .failure(MetadataCameraViewControllerError.cameraNotReady))
      return
    }

    isStartingRecording = true
    recordButton.isEnabled = false
    switchCameraButton.isEnabled = false
    recorder.startRecording(durationSeconds: durationSeconds) { [weak self] result in
      guard let self else { return }
      self.isStartingRecording = false
      self.recordButton.isEnabled = true
      self.completeFlow(with: result)
    }
  }

  private func completeFlow(with result: Result<URL, Error>) {
    guard !hasCompletedFlow else { return }
    hasCompletedFlow = true
    recorder.stopSession()
    onRecordingFinished?(result)
  }

  private func cancelPreview() {
    guard !hasCompletedFlow else { return }
    hasCompletedFlow = true
    recorder.stopSession()
    onPreviewCancelled?()
  }

  private func setControlsEnabled(_ isEnabled: Bool) {
    recordButton.isEnabled = isEnabled
    switchCameraButton.isEnabled = isEnabled
    flashButton.isEnabled = isEnabled
    zoomStackView.isUserInteractionEnabled = isEnabled
  }

  private func updateRecordingUI(isRecording: Bool) {
    recordButtonInnerWidthConstraint?.constant = isRecording ? 28 : 58
    recordButtonInnerHeightConstraint?.constant = isRecording ? 28 : 58
    recordButtonInnerView.layer.cornerRadius = isRecording ? 7 : 29
    switchCameraButton.alpha = isRecording ? 0.35 : 1
    switchCameraButton.isEnabled = !isRecording

    UIView.animate(withDuration: 0.18) {
      self.recordButton.layoutIfNeeded()
    }
  }

  private func refreshTorchAvailability() {
    recorder.isTorchAvailable { [weak self] isAvailable in
      self?.flashButton.isHidden = !isAvailable
    }
  }

  private func updateZoomButtonSelection(selectedZoomFactor: CGFloat) {
    for case let button as UIButton in zoomStackView.arrangedSubviews {
      let buttonZoomFactor = CGFloat(button.tag) / 10
      let isSelected = abs(buttonZoomFactor - selectedZoomFactor) < 0.1
      button.backgroundColor = isSelected
        ? UIColor.white.withAlphaComponent(0.92)
        : UIColor.black.withAlphaComponent(0.42)
      button.setTitleColor(isSelected ? .black : .white, for: .normal)
    }
  }

  private func zoomTitle(for zoomFactor: CGFloat) -> String {
    if abs(zoomFactor - 1) < 0.01 {
      return "1x"
    }
    return String(format: "%.1fx", locale: Locale(identifier: "en_US_POSIX"), zoomFactor)
  }

  private func formatElapsedTime(_ elapsedTime: TimeInterval) -> String {
    let totalSeconds = max(0, Int(elapsedTime.rounded(.down)))
    let minutes = totalSeconds / 60
    let seconds = totalSeconds % 60
    return String(format: "%02d:%02d", minutes, seconds)
  }

  private func showFocusIndicator(at point: CGPoint) {
    focusIndicatorView.center = point
    focusIndicatorView.transform = CGAffineTransform(scaleX: 1.2, y: 1.2)
    focusIndicatorView.alpha = 1

    UIView.animate(
      withDuration: 0.18,
      animations: {
        self.focusIndicatorView.transform = .identity
      },
      completion: { _ in
        UIView.animate(withDuration: 0.35, delay: 0.35, options: []) {
          self.focusIndicatorView.alpha = 0
        }
      }
    )
  }

  @objc private func closeButtonTapped() {
    if recorder.isRecording {
      recorder.stopRecording()
    } else {
      cancelPreview()
    }
  }

  @objc private func recordButtonTapped() {
    if recorder.isRecording {
      recorder.stopRecording()
    } else {
      beginRecording(durationSeconds: durationSeconds)
    }
  }

  @objc private func flashButtonTapped() {
    recorder.toggleTorch { [weak self] result in
      guard let self else { return }
      if case .success(let isEnabled) = result {
        self.isTorchEnabled = isEnabled
        self.flashButton.setImage(
          UIImage(systemName: isEnabled ? "bolt.fill" : "bolt.slash.fill"),
          for: .normal
        )
      }
    }
  }

  @objc private func switchCameraButtonTapped() {
    setControlsEnabled(false)
    recorder.switchCamera { [weak self] result in
      guard let self else { return }
      self.setControlsEnabled(true)
      self.refreshTorchAvailability()

      if case .failure(let error) = result {
        self.completeFlow(with: .failure(error))
      }
    }
  }

  @objc private func zoomButtonTapped(_ sender: UIButton) {
    let zoomFactor = CGFloat(sender.tag) / 10
    recorder.setZoomFactor(zoomFactor) { [weak self] appliedZoomFactor in
      guard let self else { return }
      self.selectedZoomFactor = appliedZoomFactor
      self.updateZoomButtonSelection(selectedZoomFactor: appliedZoomFactor)
    }
  }

  @objc private func handleFocusTap(_ gesture: UITapGestureRecognizer) {
    guard gesture.state == .ended else { return }
    let tapPoint = gesture.location(in: overlayView)
    let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: tapPoint)
    recorder.focus(at: devicePoint)
    showFocusIndicator(at: tapPoint)
  }

  @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
    switch gesture.state {
    case .began:
      recorder.currentZoomFactor { [weak self] zoomFactor in
        self?.pinchStartZoomFactor = zoomFactor
      }
    case .changed:
      let targetZoom = pinchStartZoomFactor * gesture.scale
      recorder.setZoomFactor(targetZoom) { [weak self] appliedZoomFactor in
        guard let self else { return }
        self.selectedZoomFactor = appliedZoomFactor
        self.updateZoomButtonSelection(selectedZoomFactor: appliedZoomFactor)
      }
    default:
      break
    }
  }
}

extension MetadataCameraViewController: MetadataVideoRecorderDelegate {
  func metadataVideoRecorder(
    _ recorder: MetadataVideoRecorder,
    didChangeRecordingState isRecording: Bool
  ) {
    isStartingRecording = false
    recordButton.isEnabled = true
    updateRecordingUI(isRecording: isRecording)
  }

  func metadataVideoRecorder(
    _ recorder: MetadataVideoRecorder,
    didUpdateElapsedTime elapsedTime: TimeInterval
  ) {
    timerLabel.text = formatElapsedTime(elapsedTime)
  }
}

enum MetadataCameraViewControllerError: LocalizedError {
  case cameraNotReady
  case recordingNotActive

  var errorDescription: String? {
    switch self {
    case .cameraNotReady:
      return "Camera preview is not ready yet."
    case .recordingNotActive:
      return "No active recording is available to stop."
    }
  }
}
