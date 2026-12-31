/// What came of reading an account's calendars.
nonisolated enum CalendarReading: Sendable {
    case taken
    /// A change, or a later reading, made it out of date before it came.
    case overtaken
    case failed
}
