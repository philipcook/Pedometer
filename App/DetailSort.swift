import Foundation

enum DetailSort {
  case chronological
  case steps

  func sorted<Row>(
    _ rows: [Row], date: KeyPath<Row, Date>, totals: KeyPath<Row, Totals>
  ) -> [Row] {
    rows.sorted { lhs, rhs in
      let leftDate = lhs[keyPath: date]
      let rightDate = rhs[keyPath: date]
      if self == .steps {
        switch (lhs[keyPath: totals].steps, rhs[keyPath: totals].steps) {
        case let (left?, right?) where left != right: return left > right
        case (_?, nil): return true
        case (nil, _?): return false
        default: break
        }
      }
      return leftDate < rightDate
    }
  }
}
