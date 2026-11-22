// SwiftUI views drawn inside the EYYE24 report extension, styled after the
// Flutter dashboard (EYYE24 red/coral, navy, rounded cards). NOT YET AN XCODE
// TARGET — see docs/SCREEN_TIME.md.

import FamilyControls
import ManagedSettings
import SwiftUI

private enum Brand {
  static let primary = Color(red: 0xDE / 255, green: 0x2F / 255, blue: 0x4A / 255)
  static let navy = Color(red: 0x12 / 255, green: 0x1F / 255, blue: 0x54 / 255)
  static let success = Color(red: 0x15 / 255, green: 0x80 / 255, blue: 0x3D / 255)
  static let error = Color(red: 0xB3 / 255, green: 0x26 / 255, blue: 0x1E / 255)
  static let track = Color(red: 0xF6 / 255, green: 0xF6 / 255, blue: 0xF9 / 255)
  static let secondary = Color(red: 0x5A / 255, green: 0x5F / 255, blue: 0x73 / 255)
}

func formatDuration(_ seconds: TimeInterval) -> String {
  let minutes = Int(seconds / 60)
  let h = minutes / 60
  let m = minutes % 60
  if h == 0 { return "\(m)m" }
  if m == 0 { return "\(h)h" }
  return "\(h)h \(m)m"
}

struct DayReportView: View {
  let configuration: DayConfiguration

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        summary
        Text("App usage").font(.headline)
        if configuration.apps.isEmpty {
          Text("No app use recorded today yet.").foregroundColor(Brand.secondary)
        } else {
          ForEach(configuration.apps) { app in row(app) }
        }
      }
      .padding(16)
    }
  }

  private var summary: some View {
    let limit = configuration.limitMinutes.map { TimeInterval($0 * 60) }
    let progress = limit.map { min(configuration.total / max($0, 1), 1) } ?? 0
    let over = limit.map { configuration.total > $0 } ?? false
    return VStack(spacing: 10) {
      ZStack {
        Circle().stroke(Brand.track, lineWidth: 14)
        if limit != nil {
          Circle()
            .trim(from: 0, to: progress)
            .stroke(over ? Brand.error : Brand.primary, style: StrokeStyle(lineWidth: 14, lineCap: .round))
            .rotationEffect(.degrees(-90))
        }
        VStack(spacing: 2) {
          Text(formatDuration(configuration.total)).font(.system(size: 26, weight: .heavy))
          if let minutes = configuration.limitMinutes {
            Text("of \(formatDuration(TimeInterval(minutes * 60))) limit")
              .font(.footnote).foregroundColor(Brand.secondary)
          } else {
            Text("today").font(.footnote).foregroundColor(Brand.secondary)
          }
        }
      }
      .frame(width: 150, height: 150)
      if let limit {
        Text(
          over
            ? "Over limit by \(formatDuration(configuration.total - limit))"
            : "\(formatDuration(limit - configuration.total)) remaining"
        )
        .font(.footnote.weight(.bold))
        .foregroundColor(over ? Brand.error : Brand.success)
      }
    }
    .frame(maxWidth: .infinity)
  }

  private func row(_ app: AppRow) -> some View {
    let share = configuration.total > 0 ? app.duration / configuration.total : 0
    return VStack(alignment: .leading, spacing: 6) {
      HStack {
        if let token = app.token {
          Label(token).labelStyle(.titleAndIcon).lineLimit(1)
        } else {
          Text(app.name ?? "App").lineLimit(1)
        }
        Spacer()
        Text(formatDuration(app.duration)).font(.subheadline.weight(.bold))
      }
      ProgressView(value: share).tint(Brand.navy)
    }
  }
}

struct WeekReportView: View {
  let configuration: WeekConfiguration

  private static let weekday: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "EEE"
    return f
  }()

  var body: some View {
    let peak = max(
      configuration.days.map(\.total).max() ?? 0,
      TimeInterval((configuration.limitMinutes ?? 0) * 60), 1)
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .bottom, spacing: 8) {
        ForEach(configuration.days) { day in
          let over = configuration.limitMinutes.map { day.total > TimeInterval($0 * 60) } ?? false
          VStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 6)
              .fill(over ? Brand.primary : Brand.navy)
              .frame(height: max(4, CGFloat(day.total / peak) * 160))
            Text(Self.weekday.string(from: day.id)).font(.caption2).foregroundColor(Brand.secondary)
          }
          .frame(maxWidth: .infinity)
        }
      }
      .frame(height: 190, alignment: .bottom)
      HStack {
        stat("Daily average", formatDuration(configuration.average), nil)
        if let h = configuration.highest {
          stat("Highest", formatDuration(h.total), Self.weekday.string(from: h.id))
        }
        if let l = configuration.lowest {
          stat("Lowest", formatDuration(l.total), Self.weekday.string(from: l.id))
        }
      }
    }
    .padding(16)
  }

  private func stat(_ label: String, _ value: String, _ detail: String?) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(value).font(.headline)
      Text(label).font(.caption).foregroundColor(Brand.secondary)
      if let detail { Text(detail).font(.caption.weight(.bold)) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
