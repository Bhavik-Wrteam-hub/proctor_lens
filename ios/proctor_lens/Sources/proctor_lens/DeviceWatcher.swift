import UIKit

/// Knows how the app's window and the device's screens are used, and tells
/// when that changes. Used on the main thread only.
final class DeviceWatcher {
  private var report: ((_ signal: String, _ isActive: Bool) -> Void)?
  private var lastReported: [String: Bool] = [:]
  private var observers: [NSObjectProtocol] = []
  private var timer: Timer?

  func start(_ report: @escaping (_ signal: String, _ isActive: Bool) -> Void) {
    stop()
    self.report = report

    let changes: [Notification.Name] = [
      UIScreen.capturedDidChangeNotification,
      UIScreen.didConnectNotification,
      UIScreen.didDisconnectNotification,
      UIApplication.didBecomeActiveNotification,
    ]
    for name in changes {
      observe(name) { [weak self] in self?.check() }
    }
    observe(UIApplication.userDidTakeScreenshotNotification) { [weak self] in
      self?.report?("screenshot", true)
    }

    // Nothing announces a window of an iPad that changes its size
    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.check() }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
    check()
  }

  func stop() {
    report = nil
    lastReported = [:]
    timer?.invalidate()
    timer = nil
    observers.forEach(NotificationCenter.default.removeObserver)
    observers = []
  }

  func environment() -> [String: Bool] {
    #if targetEnvironment(simulator)
      let isSimulator = true
    #else
      let isSimulator = false
    #endif
    return [
      "isEmulator": isSimulator,
      "isDeveloperModeOn": false,
      "isUsbDebuggingOn": false,
      "isSplitScreen": isSplitScreen,
      "isPictureInPicture": false,
      "isScreenCaptured": UIScreen.main.isCaptured,
      "hasExternalDisplay": UIScreen.screens.count > 1,
    ]
  }

  private func observe(_ name: Notification.Name, _ action: @escaping () -> Void) {
    observers.append(
      NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
        action()
      })
  }

  private func check() {
    tell("splitScreen", isSplitScreen)
    tell("screenCapture", UIScreen.main.isCaptured)
    tell("externalDisplay", UIScreen.screens.count > 1)
  }

  private func tell(_ signal: String, _ isActive: Bool) {
    let last = lastReported.updateValue(isActive, forKey: signal)
    if last != isActive && (last != nil || isActive) {
      report?(signal, isActive)
    }
  }

  /// On an iPad, a window that does not fill the screen has another app
  /// beside or under it. An iPhone shows one app at a time.
  private var isSplitScreen: Bool {
    guard UIDevice.current.userInterfaceIdiom == .pad else { return false }
    let window = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .filter { $0.activationState == .foregroundActive }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
    guard let window = window else { return lastReported["splitScreen"] ?? false }
    let screen = window.screen.bounds
    return window.bounds.width * window.bounds.height < screen.width * screen.height * 0.98
  }
}
