// EYYE24 Screen Time — Apple's DeviceActivityReport hosted as a Flutter
// platform view (`com.eyye24.app/screen_time_report`, used by Dart
// IosScreenTimeReportView).
//
// NOT YET PART OF THE XCODE PROJECT — see docs/SCREEN_TIME.md. Not compiled
// or device-tested yet.
//
// The host app only asks for a report; the figures are produced and drawn
// by the sandboxed ScreenTimeReport extension. EYYE24's own code never sees
// them, and the extension cannot send them anywhere (no network access).

import Flutter
import SwiftUI
import UIKit

#if canImport(DeviceActivity)
  import DeviceActivity
#endif

final class ScreenTimeReportViewFactory: NSObject, FlutterPlatformViewFactory {
  static let viewType = "com.eyye24.app/screen_time_report"

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    let period = (args as? [String: Any])?["period"] as? String ?? "day"
    return ScreenTimeReportPlatformView(frame: frame, period: period)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}

final class ScreenTimeReportPlatformView: NSObject, FlutterPlatformView {
  private let host: UIViewController

  init(frame: CGRect, period: String) {
    #if canImport(DeviceActivity)
      if #available(iOS 16.0, *) {
        host = UIHostingController(rootView: ScreenTimeReportHost(period: period))
      } else {
        host = UIHostingController(rootView: Text("Screen Time reports need iOS 16 or later."))
      }
    #else
      host = UIHostingController(rootView: Text("Screen Time reports are unavailable."))
    #endif
    host.view.frame = frame
    host.view.backgroundColor = .clear
    super.init()
  }

  func view() -> UIView { host.view }
}

#if canImport(DeviceActivity)

  @available(iOS 16.0, *)
  extension DeviceActivityReport.Context {
    // Must match ios/ScreenTime/ScreenTimeReport/ScreenTimeReportExtension.swift.
    static let eyye24Day = Self("eyye24.day")
    static let eyye24Week = Self("eyye24.week")
  }

  @available(iOS 16.0, *)
  struct ScreenTimeReportHost: View {
    let period: String

    var body: some View {
      let calendar = Calendar.current
      let now = Date()
      let today = calendar.startOfDay(for: now)
      if period == "week" {
        let start = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        DeviceActivityReport(
          .eyye24Week,
          filter: DeviceActivityFilter(
            segment: .daily(during: DateInterval(start: start, end: now)),
            users: .all,
            devices: .init([.iPhone])))
      } else {
        DeviceActivityReport(
          .eyye24Day,
          filter: DeviceActivityFilter(
            segment: .daily(during: DateInterval(start: today, end: now)),
            users: .all,
            devices: .init([.iPhone])))
      }
    }
  }

#endif
