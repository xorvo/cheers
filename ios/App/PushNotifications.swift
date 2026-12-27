import UIKit
import UserNotifications

@MainActor
struct PushDelivery {
  var authorize: (_ prompt: Bool) async throws -> Bool
  var register: () -> Void
  var unregister: () -> Void
  var clearAlerts: () -> Void
  var send: (SharedConnection, PushSettings, String?) async throws -> Void

  static var live: Self {
    Self(
      authorize: { prompt in
        #if DEBUG || targetEnvironment(simulator)
          throw SharedAPIError(
            "Push notifications require the TestFlight or App Store app on iPhone.")
        #else
          let center = UNUserNotificationCenter.current()
          if await center.notificationSettings().authorizationStatus == .notDetermined && prompt {
            return try await center.requestAuthorization(options: [.alert, .sound])
          }
          return await center.notificationSettings().authorizationStatus == .authorized
        #endif
      },
      register: { UIApplication.shared.registerForRemoteNotifications() },
      unregister: { UIApplication.shared.unregisterForRemoteNotifications() },
      clearAlerts: { UNUserNotificationCenter.current().removeAllDeliveredNotifications() },
      send: { connection, settings, token in
        try await SharedAPI(connection).configurePush(settings, deviceToken: token)
      })
  }
}

@MainActor
final class PushNotifications: NSObject, ObservableObject, UIApplicationDelegate,
  UNUserNotificationCenterDelegate
{
  enum Status: Equatable {
    case idle, saving, registering, denied
    case failed(String)
  }

  @Published private(set) var status: Status = .idle
  private weak var inbox: Inbox?
  private var launchItemID: String?
  private var deviceID: String?
  private var token: String?
  private var revision = 0
  private var worker: Task<Void, Never>?
  private var promptRequested = false
  private var needsRegistration = false
  private let delivery: PushDelivery

  override init() {
    delivery = .live
    super.init()
  }

  init(delivery: PushDelivery) {
    self.delivery = delivery
    super.init()
  }

  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return true
  }

  // Ask iOS for the current token on each activation. It never goes into the cache.
  func attach(_ inbox: Inbox) {
    self.inbox = inbox
    if !inbox.restoreFailed, let id = launchItemID {
      launchItemID = nil
      inbox.openAlert(id)
    }
    let id = inbox.pairing?.device.id
    if id != deviceID {
      revision += 1
      promptRequested = false
      needsRegistration = false
      token = nil
      status = .idle
      deviceID = id
    }
    guard id != nil, inbox.notifications.mode != .off || inbox.queue?.notificationsPending == true
    else { return }
    needsRegistration = inbox.notifications.mode != .off
    schedule()
  }

  func update(_ settings: PushSettings) {
    guard let inbox, inbox.pairing?.device.id == deviceID, settings != inbox.notifications
    else { return }
    let old = inbox.notifications
    // While alerts are off, source preferences are for the next opt-in.
    // Never cancel a pending opt-out or trigger a new APNs registration.
    let localOnly = old.mode == .off && settings.mode == .off
      && inbox.queue?.notificationsPending != true
    do {
      try inbox.storeNotifications(settings, pending: !localOnly)
    } catch {
      status = .failed("Couldn’t save settings on this iPhone.")
      return
    }
    if localOnly { return }
    if settings.mode == .off || (!old.privatePreview && settings.privatePreview) {
      delivery.clearAlerts()
    }
    if settings.mode == .off {
      delivery.unregister()
      token = nil
      promptRequested = false
      needsRegistration = false
    } else if old.mode == .off {
      promptRequested = true
      needsRegistration = true
    }
    schedule()
  }

  func retryIfNeeded() {
    guard case .failed = status else { return }
    retry()
  }

  func retry() {
    guard let inbox, inbox.notifications.mode != .off || inbox.queue?.notificationsPending == true
    else { return }
    needsRegistration = token == nil && inbox.notifications.mode != .off
    schedule()
  }

  // Serialize requests so a delayed older write cannot overwrite a privacy change.
  private func schedule() {
    revision += 1
    status = .saving
    guard worker == nil else { return }
    worker = Task {
      defer { worker = nil }
      while let inbox, let pairing = inbox.pairing, pairing.device.id == deviceID {
        let current = revision
        let settings = inbox.notifications
        do {
          // Disable with the minimal defaults even if old rules are no longer valid.
          var upload = settings.mode == .off ? PushSettings() : settings
          var denied = false
          if settings.mode != .off {
            let prompt = promptRequested
            promptRequested = false
            let authorized = try await delivery.authorize(prompt)
            guard revision == current else { continue }
            if !authorized {
              // Also remove a prior subscription if permission was revoked in Settings.
              delivery.unregister()
              token = nil
              upload = PushSettings()
              denied = true
            } else {
              if needsRegistration {
                needsRegistration = false
                delivery.register()
              }
              guard token != nil else {
                status = .registering
                return
              }
            }
          }
          try await delivery.send(pairing.connection, upload, token)
          guard revision == current else { continue }
          if inbox.queue?.notificationsPending == true {
            try inbox.storeNotifications(settings, pending: false)
          }
          status = denied ? .denied : .idle
        } catch {
          guard revision == current else { continue }
          status = .failed(error.localizedDescription)
        }
        return
      }
    }
  }

  func registered(_ data: Data) {
    guard let inbox, inbox.notifications.mode != .off, inbox.pairing?.device.id == deviceID
    else { return }
    token = data.map { String(format: "%02x", $0) }.joined()
    schedule()
  }

  func application(
    _ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    registered(deviceToken)
  }

  func application(
    _ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    guard let inbox, inbox.notifications.mode != .off else { return }
    status = .failed("Apple couldn’t register this iPhone. \(error.localizedDescription)")
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    guard let inbox else { return [] }
    Task { await inbox.refresh() }
    guard inbox.notifications.mode != .off, inbox.queue?.notificationsPending != true else {
      return []
    }
    return notification.request.content.sound == nil ? [.banner, .list] : [.banner, .list, .sound]
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
    openAlert(response.notification.request.content.userInfo)
  }

  func openAlert(_ payload: [AnyHashable: Any]) {
    // Only the item ID is actionable. Fetch content and links from the paired server.
    let id = (payload["itemID"] as? String).flatMap { UUID(uuidString: $0) == nil ? nil : $0 }
    guard let inbox, !inbox.restoreFailed else {
      launchItemID = id
      return
    }
    inbox.openAlert(id)
  }

  func disconnect() async {
    guard let inbox, !inbox.syncing else { return }
    if inbox.notifications.mode != .off {
      var settings = inbox.notifications
      settings.mode = .off
      update(settings)
    } else if inbox.queue?.notificationsPending == true {
      retry()
    }
    await waitForUpdates()
    guard inbox.notifications.mode == .off, inbox.queue?.notificationsPending != true else {
      return
    }
    delivery.clearAlerts()
    inbox.disconnect()
  }

  func waitForUpdates() async { await worker?.value }
}

extension PushSettings {
  func canToggleMute(_ source: String) -> Bool {
    mutedSources.contains(source) || (!source.isEmpty && mutedSources.count < 256)
  }
}

extension PushNotifications {
  func toggleMute(_ source: String) {
    guard var settings = inbox?.notifications, settings.canToggleMute(source) else { return }
    if settings.mutedSources.contains(source) {
      settings.mutedSources.removeAll { $0 == source }
    } else {
      settings.mutedSources.append(source)
    }
    update(settings)
  }
}
