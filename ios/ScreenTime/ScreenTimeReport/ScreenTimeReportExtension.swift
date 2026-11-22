// EYYE24 Screen Time report extension (Device Activity Report Extension).
//
// NOT YET AN XCODE TARGET — see docs/SCREEN_TIME.md. Not compiled or
// device-tested yet. Deployment target: iOS 16.0.
//
// Runs in Apple's sandbox: it may read Screen Time data and draw it, but it
// has no network access and cannot hand the data back to the app. Nothing
// here is stored or logged. App names come from Apple; where Apple withholds
// them (e.g. no bundle identifier / display name outside the EU), the row is
// drawn from the opaque token with Label(token), which Apple renders itself.

import DeviceActivity
import FamilyControls
import ManagedSettings
import SwiftUI

extension DeviceActivityReport.Context {
  // Must match ios/ScreenTime/Runner/ScreenTimeReportView.swift.
  static let eyye24Day = Self("eyye24.day")
  static let eyye24Week = Self("eyye24.week")
}

@main
struct EYYE24ScreenTimeReport: DeviceActivityReportExtension {
  var body: some DeviceActivityReportScene {
    DayReport { DayReportView(configuration: $0) }
    WeekReport { WeekReportView(configuration: $0) }
  }
}

/// Optional, non-sensitive daily limit shared by the app (App Group).
func sharedDailyLimitMinutes() -> Int? {
  let value = UserDefaults(suiteName: "group.com.eyye24.app.screentime")?
    .integer(forKey: "dailyLimitMinutes") ?? 0
  return value > 0 ? value : nil
}

// MARK: - Day

struct AppRow: Identifiable {
  let id: String
  let name: String?
  let token: ApplicationToken?
  let duration: TimeInterval
}

struct DayConfiguration {
  let total: TimeInterval
  let apps: [AppRow]
  let limitMinutes: Int?
}

struct DayReport: DeviceActivityReportScene {
  let context: DeviceActivityReport.Context = .eyye24Day
  let content: (DayConfiguration) -> DayReportView

  func makeConfiguration(
    representing data: DeviceActivityResults<DeviceActivityData>
  ) async -> DayConfiguration {
    var total: TimeInterval = 0
    var byApp: [String: AppRow] = [:]
    for await device in data {
      for await segment in device.activitySegments {
        total += segment.totalActivityDuration
        for await category in segment.categories {
          for await activity in category.applications {
            let app = activity.application
            let key =
              app.bundleIdentifier ?? app.localizedDisplayName
              ?? app.token.map { "\($0.hashValue)" } ?? UUID().uuidString
            let previous = byApp[key]?.duration ?? 0
            byApp[key] = AppRow(
              id: key, name: app.localizedDisplayName, token: app.token,
              duration: previous + activity.totalActivityDuration)
          }
        }
      }
    }
    let apps = byApp.values.sorted { $0.duration > $1.duration }
    return DayConfiguration(total: total, apps: Array(apps.prefix(8)), limitMinutes: sharedDailyLimitMinutes())
  }
}

// MARK: - Week

struct DayTotal: Identifiable {
  let id: Date
  let total: TimeInterval
}

struct WeekConfiguration {
  let days: [DayTotal]
  let limitMinutes: Int?
  var average: TimeInterval { days.isEmpty ? 0 : days.map(\.total).reduce(0, +) / Double(days.count) }
  var highest: DayTotal? { days.max { $0.total < $1.total } }
  var lowest: DayTotal? { days.min { $0.total < $1.total } }
}

struct WeekReport: DeviceActivityReportScene {
  let context: DeviceActivityReport.Context = .eyye24Week
  let content: (WeekConfiguration) -> WeekReportView

  func makeConfiguration(
    representing data: DeviceActivityResults<DeviceActivityData>
  ) async -> WeekConfiguration {
    let calendar = Calendar.current
    var totals: [Date: TimeInterval] = [:]
    for await device in data {
      for await segment in device.activitySegments {
        let day = calendar.startOfDay(for: segment.dateInterval.start)
        totals[day, default: 0] += segment.totalActivityDuration
      }
    }
    let days = totals.map { DayTotal(id: $0.key, total: $0.value) }.sorted { $0.id < $1.id }
    return WeekConfiguration(days: days, limitMinutes: sharedDailyLimitMinutes())
  }
}
