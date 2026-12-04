import Foundation

/// Voice processing can leave recognition deaf: the mic hears sound, the recognizer returns no words.
/// Two such sessions in a row (each long and loud enough) mean: turn voice processing off.
public struct DeafSessions: Sendable {
    public var minDuration: TimeInterval = 8
    /// Level reports above the threshold (about 12 per second).
    public var minLoudTicks = 6
    public var limit = 2
    private var count = 0

    public init() {}

    /// Returns true when the fallback should happen now.
    public mutating func sessionEnded(duration: TimeInterval, loudTicks: Int, heardWords: Bool) -> Bool {
        if heardWords {
            count = 0
            return false
        }
        guard duration >= minDuration, loudTicks >= minLoudTicks else { return false }
        count += 1
        return count >= limit
    }
}
