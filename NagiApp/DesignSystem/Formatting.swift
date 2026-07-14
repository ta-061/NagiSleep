import Foundation

enum SleepFormatting {
  static func duration(minutes: Int) -> String {
    duration(seconds: TimeInterval(minutes * 60))
  }

  static func duration(seconds: TimeInterval) -> String {
    let totalMinutes = max(0, Int((seconds / 60).rounded()))
    let hours = totalMinutes / 60
    let minutes = totalMinutes % 60
    if minutes == 0 {
      return String(format: String(localized: "format.hours"), hours)
    }
    return String(format: String(localized: "format.hours_minutes"), hours, minutes)
  }

  static func time(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
  }

  static func shortDate(_ date: Date) -> String {
    date.formatted(.dateTime.month(.abbreviated).day())
  }
}
