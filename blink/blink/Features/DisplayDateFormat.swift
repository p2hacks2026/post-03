import Foundation

enum DisplayDateFormat {
    case fullDate
    case shortDate
    case yearMonth
    case year
    case time

    func string(from date: Date) -> String {
        let format: Date.FormatString
        switch self {
        case .fullDate:
            format = "\(month: .twoDigits)月\(day: .twoDigits)日（\(weekday: .abbreviated)）"
        case .shortDate:
            format = "\(month: .twoDigits)/\(day: .twoDigits)"
        case .yearMonth:
            format = "\(year: .defaultDigits)年\(month: .defaultDigits)月"
        case .year:
            format = "\(year: .defaultDigits)年"
        case .time:
            format = "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)"
        }

        return date.formatted(.verbatim(
            format,
            locale: Locale(identifier: "ja_JP"),
            timeZone: .autoupdatingCurrent,
            calendar: Calendar(identifier: .gregorian)
        ))
    }
}
