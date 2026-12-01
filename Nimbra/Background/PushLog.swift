import os

/// Diagnostics for push wake-ups, read from the device log (subsystem
/// `com.riangle.nimbra`, category `push`). Never an address, a hint, an id or a token:
/// only what happened.
nonisolated enum PushLog {
    static let logger = Logger(subsystem: "com.riangle.nimbra", category: "push")
}
