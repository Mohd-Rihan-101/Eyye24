// EYYE24 Screen Time — iOS host-app side.
//
// NOT YET PART OF THE XCODE PROJECT. Add this file to the Runner target in
// Xcode and follow docs/SCREEN_TIME.md (Family Controls capability, report
// and monitor extensions, registration in AppDelegate). Written on Windows
// and NOT compiled or device-tested yet.
//
// Channel `com.eyye24.app/screen_time` — Dart side:
// lib/features/screen_time/data/screen_time_native_api.dart
//
// Privacy: EYYE24 never reads iPhone usage figures. Usage is shown only by
// Apple's DeviceActivityReport (ScreenTimeReportView.swift), rendered by the
// sandboxed report extension. Opaque app/category tokens from the picker
// stay in this app's UserDefaults and are never sent to Dart or a server.

import Flutter
import SwiftUI
import UIKit

#if canImport(FamilyControls)
  import DeviceActivity
  import FamilyControls
#endif

final class ScreenTimeChannel {
  static let name = "com.eyye24.app/screen_time"
  private let channel: FlutterMethodChannel

  /// Kept alive for the app's lifetime.
  private static var instance: ScreenTimeChannel?

  /// Call from AppDelegate.didInitializeImplicitFlutterEngine.
  static func register(with registrar: FlutterPluginRegistrar) {
    instance = ScreenTimeChannel(messenger: registrar.messenger())
    registrar.register(
      ScreenTimeReportViewFactory(), withId: ScreenTimeReportViewFactory.viewType)
  }

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: Self.name, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      #if canImport(FamilyControls)
        if #available(iOS 16.0, *) {
          ScreenTimeService.shared.handle(call, result: result)
          return
        }
      #endif
      if call.method == "authorizationStatus" {
        result("unsupported")
      } else {
        result(
          FlutterError(
            code: "UNAVAILABLE", message: "Screen Time needs iOS 16 or later.", details: nil))
      }
    }
  }
}

#if canImport(FamilyControls)

  @available(iOS 16.0, *)
  extension DeviceActivityName {
    /// The single daily schedule used for limit alerts.
    static let eyye24Daily = Self("eyye24.daily")
  }

  /// App Group shared with the report extension, used ONLY for the daily
  /// limit (minutes) so the report can show remaining time. Optional: if the
  /// group is not configured the report just omits the limit.
  let eyye24ScreenTimeAppGroup = "group.com.eyye24.app.screentime"

  @available(iOS 16.0, *)
  final class ScreenTimeService {
    static let shared = ScreenTimeService()

    private let authorization = AuthorizationCenter.shared
    private let activityCenter = DeviceActivityCenter()
    private let defaults = UserDefaults.standard
    private let selectionKey = "eyye24.screenTime.selection"
    private let thresholdKey = "eyye24.screenTime.thresholdMinutes"

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
      let args = call.arguments as? [String: Any]
      switch call.method {
      case "authorizationStatus":
        result(statusString())

      case "requestAuthorization":
        // .child must run on the child's iPhone; Apple then asks a parent /
        // guardian of the Apple Family Sharing group to approve.
        let member: FamilyControlsMember =
          (args?["member"] as? String) == "child" ? .child : .individual
        Task { @MainActor in
          do {
            try await self.authorization.requestAuthorization(for: member)
          } catch {
            // Cancelled / denied / not in a Family Sharing group: the status
            // below tells Dart what happened. The error is not logged.
          }
          result(self.statusString())
        }

      case "revokeAuthorization":
        authorization.revokeAuthorization { _ in
          DispatchQueue.main.async { result(nil) }
        }

      case "pickActivities":
        presentPicker(result: result)

      case "limitAlertsStatus":
        result(alertsStatus())

      case "startLimitAlerts":
        guard let minutes = args?["thresholdMinutes"] as? Int, minutes > 0 else {
          result(FlutterError(code: "BAD_ARGS", message: "thresholdMinutes required.", details: nil))
          return
        }
        do {
          try startAlerts(minutes: minutes)
          result(nil)
        } catch {
          result(FlutterError(code: "UNAVAILABLE", message: "Could not start alerts.", details: nil))
        }

      case "stopLimitAlerts":
        activityCenter.stopMonitoring([.eyye24Daily])
        defaults.removeObject(forKey: thresholdKey)
        result(nil)

      case "shareDailyLimit":
        if let minutes = args?["minutes"] as? Int {
          UserDefaults(suiteName: eyye24ScreenTimeAppGroup)?.set(minutes, forKey: "dailyLimitMinutes")
        }
        result(nil)

      default:
        result(FlutterMethodNotImplemented)
      }
    }

    private func statusString() -> String {
      switch authorization.authorizationStatus {
      case .notDetermined: return "notDetermined"
      case .denied: return "denied"
      case .approved: return "approved"
      @unknown default:
        // Newer SDK states (e.g. approvedWithDataAccess) are still "approved"
        // for EYYE24: it never depends on raw activity data access.
        return "approved"
      }
    }

    // MARK: Picker

    private func loadSelection() -> FamilyActivitySelection? {
      guard let data = defaults.data(forKey: selectionKey) else { return nil }
      return try? JSONDecoder().decode(FamilyActivitySelection.self, from: data)
    }

    private func counts(_ s: FamilyActivitySelection?) -> [String: Int] {
      [
        "applications": s?.applicationTokens.count ?? 0,
        "categories": s?.categoryTokens.count ?? 0,
        "webDomains": s?.webDomainTokens.count ?? 0,
      ]
    }

    private func presentPicker(result: @escaping FlutterResult) {
      guard let presenter = Self.topViewController() else {
        result(FlutterError(code: "UNAVAILABLE", message: "No window to present from.", details: nil))
        return
      }
      weak var hostRef: UIViewController?
      let sheet = ActivityPickerSheet(selection: loadSelection() ?? FamilyActivitySelection()) {
        [weak self] picked in
        hostRef?.dismiss(animated: true)
        guard let self else { return }
        if let picked {
          if let data = try? JSONEncoder().encode(picked) {
            self.defaults.set(data, forKey: self.selectionKey)
          }
          result(self.counts(picked))
        } else {
          result(nil)
        }
      }
      let host = UIHostingController(rootView: sheet)
      hostRef = host
      presenter.present(host, animated: true)
    }

    // MARK: Limit alerts (DeviceActivity threshold -> monitor extension notification)

    private func startAlerts(minutes: Int) throws {
      guard let s = loadSelection(),
        !(s.applicationTokens.isEmpty && s.categoryTokens.isEmpty && s.webDomainTokens.isEmpty)
      else {
        throw NSError(domain: "EYYE24ScreenTime", code: 1)
      }
      let schedule = DeviceActivitySchedule(
        intervalStart: DateComponents(hour: 0, minute: 0),
        intervalEnd: DateComponents(hour: 23, minute: 59),
        repeats: true)
      let event = DeviceActivityEvent(
        applications: s.applicationTokens,
        categories: s.categoryTokens,
        webDomains: s.webDomainTokens,
        threshold: DateComponents(hour: minutes / 60, minute: minutes % 60))
      // The minutes ride in the event name so the monitor extension can word
      // its notification without any shared storage.
      let name = DeviceActivityEvent.Name("eyye24.dailyLimit.\(minutes)")
      activityCenter.stopMonitoring([.eyye24Daily])
      try activityCenter.startMonitoring(.eyye24Daily, during: schedule, events: [name: event])
      defaults.set(minutes, forKey: thresholdKey)
    }

    private func alertsStatus() -> [String: Any] {
      let monitoring = activityCenter.activities.contains(.eyye24Daily)
      var map: [String: Any] = ["selection": counts(loadSelection())]
      if monitoring, defaults.object(forKey: thresholdKey) != nil {
        map["thresholdMinutes"] = defaults.integer(forKey: thresholdKey)
      }
      return map
    }

    static func topViewController() -> UIViewController? {
      let root = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
        .first { $0.isKeyWindow }?.rootViewController
      var top = root
      while let presented = top?.presentedViewController { top = presented }
      return top
    }
  }

  @available(iOS 16.0, *)
  private struct ActivityPickerSheet: View {
    @State var selection: FamilyActivitySelection
    let onDone: (FamilyActivitySelection?) -> Void

    var body: some View {
      NavigationView {
        FamilyActivityPicker(selection: $selection)
          .navigationTitle("Choose apps")
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button("Cancel") { onDone(nil) }
            }
            ToolbarItem(placement: .confirmationAction) {
              Button("Done") { onDone(selection) }
            }
          }
      }
    }
  }

#endif
