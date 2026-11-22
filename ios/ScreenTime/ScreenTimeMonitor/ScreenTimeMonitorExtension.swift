// EYYE24 Screen Time monitor extension (Device Activity Monitor Extension).
//
// NOT YET AN XCODE TARGET — see docs/SCREEN_TIME.md. Not compiled or
// device-tested yet. Deployment target: iOS 16.0.
//
// Called by iOS when the chosen apps/categories reach the daily threshold
// set by ScreenTimeChannel.swift. It only posts a local notification — it
// does NOT block or shield anything (no ManagedSettings store is used).

import DeviceActivity
import UserNotifications

class EYYE24ScreenTimeMonitor: DeviceActivityMonitor {
  override func eventDidReachThreshold(
    _ event: DeviceActivityEvent.Name, activity: DeviceActivityName
  ) {
    super.eventDidReachThreshold(event, activity: activity)
    // Event name: "eyye24.dailyLimit.<minutes>".
    let minutes = Int(event.rawValue.split(separator: ".").last ?? "") ?? 0
    let content = UNMutableNotificationContent()
    content.title = "Daily limit reached"
    content.body =
      minutes > 0
      ? "Your chosen apps reached \(Self.format(minutes)) today. Nothing is blocked."
      : "Your chosen apps reached today's limit. Nothing is blocked."
    content.sound = .default
    UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: "eyye24.screenTime.dailyLimit", content: content, trigger: nil))
  }

  private static func format(_ minutes: Int) -> String {
    let h = minutes / 60
    let m = minutes % 60
    if h == 0 { return "\(m)m" }
    return m == 0 ? "\(h)h" : "\(h)h \(m)m"
  }
}
