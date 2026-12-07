import Testing
import Foundation
@testable import QuizzerAI

// MARK: - ReminderManager Tests
//
// Covers:
// - Default values (hour = 20, minute = 0) when UserDefaults is empty
// - Init loads saved values from UserDefaults
// - isInitialized guard: init with isEnabled=true does NOT crash
//   (scheduleReminder fails silently — UNUserNotificationCenter is not available
//   in the test host, but the guard prevents the call during init anyway)
// - isEnabled, reminderHour, reminderMinute all persist to UserDefaults via didSet
// - reminderTime getter constructs the correct hour/minute Date components
// - reminderTime setter decomposes Date into reminderHour / reminderMinute
//
// ISOLATION: Swift Testing creates a fresh struct per test. init() removes all
// `reminder_*` UserDefaults keys before each test so stored state from a previous
// test or simulator run cannot bleed in.
//
// NOTE: scheduleReminder() and cancelReminder() call UNUserNotificationCenter, which
// fails silently in the unit-test host. Tests that mutate isEnabled/hour/minute after
// init will trigger these calls; that is intentional and harmless here.

@Suite("ReminderManager", .serialized)
@MainActor
struct ReminderManagerTests {

    // MARK: - Keys (mirroring private Keys enum in ReminderManager)

    private enum K {
        static let isEnabled = "reminder_isEnabled"
        static let hour      = "reminder_hour"
        static let minute    = "reminder_minute"
    }

    // MARK: - Per-test isolation

    /// Runs before every test. Wipes every key ReminderManager reads on init.
    init() {
        let d = UserDefaults.standard
        d.removeObject(forKey: K.isEnabled)
        d.removeObject(forKey: K.hour)
        d.removeObject(forKey: K.minute)
    }

    // MARK: - Default values

    @Test("Fresh manager uses default hour = 20 and minute = 0 when no UserDefaults set")
    func freshManagerDefaults() {
        let mgr = ReminderManager()
        #expect(mgr.reminderHour   == 20)
        #expect(mgr.reminderMinute == 0)
    }

    @Test("Fresh manager starts with isEnabled = false when no UserDefaults set")
    func freshManagerDisabled() {
        let mgr = ReminderManager()
        #expect(mgr.isEnabled == false)
    }

    // MARK: - Init loads saved values

    @Test("Init restores saved isEnabled value from UserDefaults")
    func initRestoresIsEnabled() {
        UserDefaults.standard.set(true, forKey: K.isEnabled)
        let mgr = ReminderManager()
        #expect(mgr.isEnabled == true)
    }

    @Test("Init restores saved hour from UserDefaults")
    func initRestoresHour() {
        UserDefaults.standard.set(9, forKey: K.hour)
        let mgr = ReminderManager()
        #expect(mgr.reminderHour == 9)
    }

    @Test("Init restores saved minute from UserDefaults")
    func initRestoresMinute() {
        UserDefaults.standard.set(30, forKey: K.minute)
        let mgr = ReminderManager()
        #expect(mgr.reminderMinute == 30)
    }

    // MARK: - isInitialized guard (init-time side-effect suppression)

    @Test("Init with isEnabled=true does not crash (isInitialized guard prevents scheduleReminder)")
    func initWithEnabledDoesNotCrash() {
        // If the isInitialized guard were absent, didSet would call scheduleReminder()
        // during property restoration in init(). In a test host UNUserNotificationCenter
        // returns an error but does NOT crash. The real value of the guard is skipping
        // the redundant OS call — and this test verifies the manager fully initialises.
        UserDefaults.standard.set(true, forKey: K.isEnabled)
        UserDefaults.standard.set(20,   forKey: K.hour)
        UserDefaults.standard.set(0,    forKey: K.minute)

        let mgr = ReminderManager()
        // Manager must fully initialize and expose correct values
        #expect(mgr.isEnabled    == true)
        #expect(mgr.reminderHour == 20)
        #expect(mgr.reminderMinute == 0)
    }

    // MARK: - isEnabled persistence

    @Test("Setting isEnabled to true persists to UserDefaults")
    func isEnabledTruePersists() {
        let mgr = ReminderManager()
        mgr.isEnabled = true
        let stored = UserDefaults.standard.bool(forKey: K.isEnabled)
        #expect(stored == true)
    }

    @Test("Setting isEnabled to false persists to UserDefaults")
    func isEnabledFalsePersists() {
        UserDefaults.standard.set(true, forKey: K.isEnabled)
        let mgr = ReminderManager()
        mgr.isEnabled = false
        let stored = UserDefaults.standard.bool(forKey: K.isEnabled)
        #expect(stored == false)
    }

    // MARK: - reminderHour / reminderMinute persistence

    @Test("Setting reminderHour persists to UserDefaults")
    func reminderHourPersists() {
        let mgr = ReminderManager()
        mgr.reminderHour = 7
        let stored = UserDefaults.standard.object(forKey: K.hour) as? Int
        #expect(stored == 7)
    }

    @Test("Setting reminderMinute persists to UserDefaults")
    func reminderMinutePersists() {
        let mgr = ReminderManager()
        mgr.reminderMinute = 45
        let stored = UserDefaults.standard.object(forKey: K.minute) as? Int
        #expect(stored == 45)
    }

    // MARK: - reminderTime getter (Date construction from hour/minute)

    @Test("reminderTime getter returns a Date whose hour and minute match stored components")
    func reminderTimeGetterComponents() {
        UserDefaults.standard.set(14, forKey: K.hour)
        UserDefaults.standard.set(30, forKey: K.minute)
        let mgr = ReminderManager()

        let components = Calendar.current.dateComponents([.hour, .minute], from: mgr.reminderTime)
        #expect(components.hour   == 14)
        #expect(components.minute == 30)
    }

    @Test("reminderTime getter default (20:00) produces hour=20 and minute=0 components")
    func reminderTimeGetterDefault() {
        let mgr = ReminderManager()
        let components = Calendar.current.dateComponents([.hour, .minute], from: mgr.reminderTime)
        #expect(components.hour   == 20)
        #expect(components.minute == 0)
    }

    // MARK: - reminderTime setter (Date decomposition into hour/minute)

    @Test("reminderTime setter decomposes Date into reminderHour and reminderMinute")
    func reminderTimeSetterRoundtrip() {
        let mgr = ReminderManager()

        // Build a Date with hour=9, minute=15 using Calendar
        var comps = DateComponents()
        comps.hour   = 9
        comps.minute = 15
        let targetDate = Calendar.current.date(from: comps) ?? Date()

        mgr.reminderTime = targetDate
        #expect(mgr.reminderHour   == 9)
        #expect(mgr.reminderMinute == 15)
    }

    @Test("reminderTime setter persists hour and minute to UserDefaults")
    func reminderTimeSetterPersists() {
        let mgr = ReminderManager()

        var comps = DateComponents()
        comps.hour   = 6
        comps.minute = 45
        mgr.reminderTime = Calendar.current.date(from: comps) ?? Date()

        let storedHour   = UserDefaults.standard.object(forKey: K.hour)   as? Int
        let storedMinute = UserDefaults.standard.object(forKey: K.minute) as? Int
        #expect(storedHour   == 6)
        #expect(storedMinute == 45)
    }

    // MARK: - Parametric: various time combinations

    @Test(
        "reminderTime roundtrip preserves hour and minute for common times",
        arguments: [
            (7,  0),
            (8,  30),
            (12, 0),
            (20, 0),
            (23, 59),
        ]
    )
    func reminderTimeRoundtripVariants(hour: Int, minute: Int) {
        let mgr = ReminderManager()

        var comps = DateComponents()
        comps.hour   = hour
        comps.minute = minute
        mgr.reminderTime = Calendar.current.date(from: comps) ?? Date()

        #expect(mgr.reminderHour   == hour)
        #expect(mgr.reminderMinute == minute)
    }
}
