import CoreLocation
import EventKit
import Foundation
import MorrowKit

/// The phone's own data for the daily show: today's calendar, reminders that are due, and where you are (for weather).
final class Phone: NSObject, PhoneData, CLLocationManagerDelegate {
    private let events = EKEventStore()
    private var manager: CLLocationManager?
    private var waiters: [CheckedContinuation<CLLocation?, Never>] = []

    func requestAccess() async {
        _ = try? await events.requestAccess(to: .event)
        _ = try? await events.requestAccess(to: .reminder)
        await MainActor.run {
            let m = CLLocationManager()
            m.delegate = self
            m.desiredAccuracy = kCLLocationAccuracyKilometer
            if m.authorizationStatus == .notDetermined { m.requestWhenInUseAuthorization() }
            manager = m
        }
    }

    func calendar() async -> [Item] {
        guard EKEventStore.authorizationStatus(for: .event) == .authorized else { return [] }
        let cal = Calendar.current
        let start = Date().addingTimeInterval(-3600)
        let tomorrowNoon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: cal.date(byAdding: .day, value: 1, to: Date())!)!
        let pred = events.predicateForEvents(withStart: start, end: tomorrowNoon, calendars: nil)
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return events.events(matching: pred).prefix(25).map { e in
            var detail = e.isAllDay ? "all day" : "\(f.string(from: e.startDate))–\(f.string(from: e.endDate))"
            if let loc = e.location, !loc.isEmpty { detail += " · \(loc.components(separatedBy: "\n").first ?? loc)" }
            if !cal.isDateInToday(e.startDate) { detail = "tomorrow " + detail }
            return Item(source: "calendar", kind: e.isAllDay ? "all-day" : "event", title: e.title ?? "Event",
                        detail: detail, when: e.startDate)
        }
    }

    func reminders() async -> [Item] {
        guard EKEventStore.authorizationStatus(for: .reminder) == .authorized else { return [] }
        let end = Calendar.current.date(byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: Date()))
        let pred = events.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
        let found: [EKReminder] = await withCheckedContinuation { c in
            events.fetchReminders(matching: pred) { c.resume(returning: $0 ?? []) }
        }
        return found.prefix(20).map { r in
            let due = r.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
            let overdue = (due ?? .distantFuture) < Date()
            return Item(source: "reminders", kind: overdue ? "overdue" : "due", title: r.title ?? "Reminder", when: due)
        }
    }

    func location() async -> (lat: Double, lon: Double, place: String)? {
        let loc: CLLocation? = await withCheckedContinuation { c in
            DispatchQueue.main.async {
                guard let m = self.manager,
                      [.authorizedWhenInUse, .authorizedAlways].contains(m.authorizationStatus) else { c.resume(returning: nil); return }
                if let recent = m.location, recent.timestamp.timeIntervalSinceNow > -1800 { c.resume(returning: recent); return }
                self.waiters.append(c)
                m.requestLocation()
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.flush(nil) }
            }
        }
        guard let loc else { return nil }
        let place = (try? await CLGeocoder().reverseGeocodeLocation(loc))?.first
        return (loc.coordinate.latitude, loc.coordinate.longitude, place?.locality ?? place?.name ?? "here")
    }

    private func flush(_ l: CLLocation?) {
        let w = waiters; waiters = []
        w.forEach { $0.resume(returning: l) }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { flush(locations.last) }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { flush(nil) }
}
