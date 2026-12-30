import Foundation

/// The calendar of all books, whatever this Mac's own is: a Hebrew or Coptic year has 13 months, and `monthNames` twelve. Only the first day of a week is the Mac's.
public let bookCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .autoupdatingCurrent
    calendar.firstWeekday = Calendar.current.firstWeekday
    return calendar
}()

/// What the clocks showed where photos were taken. Apple Photos knows the moment of a photo and its place, but not the time there: by the Mac at home
/// a sunset in San Francisco belongs to the next day. A date from here is only for naming and sorting into days, months and years, always read in this Mac's own zone.
public struct Clocks: Hashable, Sendable {
    /// Seconds to add, by the photos' ids. Those that need nothing are not in it.
    private var shifts: [String: TimeInterval] = [:]
    /// Every photo by this Mac's time: also right for a folder, whose photos have the time of the camera's clock.
    public static let home = Clocks()
    public init() {}

    public mutating func set(_ photo: Photo, longitude: Double, home: TimeZone = .autoupdatingCurrent) {
        let shift = Self.shift(longitude: longitude, at: photo.date, home: home)
        shifts[photo.id] = shift == 0 ? nil : shift
    }
    public mutating func add(_ others: Clocks) { shifts.merge(others.shifts) { $1 } }

    public func date(_ photo: Photo) -> Date { shifts[photo.id].map { photo.date + $0 } ?? photo.date }

    /// Only the longitude is known. It is up to three hours away from the time on the clocks (western Spain in summer), so near home the Mac's own zone is
    /// the better answer; farther away the full hour nearest to the sun's time is wrong by an hour or two at most, which rarely changes the day.
    static func shift(longitude: Double, at date: Date, home: TimeZone = .autoupdatingCurrent) -> TimeInterval {
        if date == .distantPast { return 0 }  // that is what a photo without a date has
        // Samoa and Tonga keep the date of New Zealand.
        let hours = (longitude < -171 ? longitude + 360 : longitude) / 15, here = Double(home.secondsFromGMT(for: date))
        return abs(hours * 3600 - here) > 3 * 3600 ? hours.rounded() * 3600 - here : 0
    }
}
