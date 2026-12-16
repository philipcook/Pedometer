import Foundation

enum HourlyRows {
  static func isEmpty(_ totals: Totals) -> Bool {
    (totals.steps == nil || totals.steps == 0) && (totals.metres == nil || totals.metres == 0)
  }

  static func visible(_ hours: [Hour], hideEmpty: Bool) -> [Hour] {
    hideEmpty ? hours.filter { !isEmpty($0.totals) } : hours
  }
}
