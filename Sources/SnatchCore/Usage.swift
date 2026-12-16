import Foundation

/// Something that happened, for usage statistics: a name fixed in the code, a number, and attributes.
///
/// What people record is none of our business, and the types see to it: an attribute is a number, a yes/no, or a
/// `Word`, and a Word can only be made from text written in this source code. A project, device or file name, a path
/// or a transcript is a `String`, and does not compile here.
public struct UsageEvent: Sendable, Equatable {
    public struct Word: Sendable, Equatable, ExpressibleByStringLiteral {
        public let text: String
        public init(stringLiteral s: StaticString) { text = s.description }
        /// A case of an enum: its raw values are in the source code too.
        public init<E: RawRepresentable & CaseIterable>(_ e: E) where E.RawValue == String { text = e.rawValue }
        private init(checked: String) { text = checked }

        /// A provider, by the id it has in `Providers`.
        public static func provider(_ id: String) -> Word { Providers.all.contains { $0.id == id } ? Word(checked: id) : "other" }
        /// A version number: digits and dots, or nothing.
        public static func version(_ s: String) -> Word {
            s.count <= 20 && !s.isEmpty && s.allSatisfy { $0.isASCII && ($0.isNumber || $0 == ".") } ? Word(checked: s) : "unknown"
        }
        /// An error by its kind only. Its text can name devices and files.
        public static func reason(_ e: Error) -> Word {
            if e is CancellationError { return "cancelled" }
            switch e as? SnatchError {
            case .writer: return "writer"
            case .capture: return "capture"
            case .notFound: return "not_found"
            case .permission: return "permission"
            case .cancelled: return "cancelled"
            case nil: return e is URLError ? "network" : "other"
            }
        }
    }
    public enum Value: Sendable, Equatable, ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral {
        case word(Word), int(Int), flag(Bool)
        public init(stringLiteral s: StaticString) { self = .word(Word(stringLiteral: s)) }
        public init(integerLiteral i: Int) { self = .int(i) }
        public init(booleanLiteral b: Bool) { self = .flag(b) }
    }
    /// `.count` adds up; the others are measured (percentiles, sums).
    public enum Unit: Sendable, Equatable { case count, seconds, milliseconds }

    public let name: Word
    public let value: Double
    public let unit: Unit
    public let attributes: [String: Value]
}

/// Where the engine and the app say what happened. Goes nowhere until someone sets `send`: the app does, when the user
/// allows it. The `snatch` CLI never does.
public final class UsageLog: Sendable {
    private let sink = Locked<(@Sendable (UsageEvent) -> Void)?>(nil)
    public init() {}
    public func send(to f: (@Sendable (UsageEvent) -> Void)?) { sink.mutate { $0 = f } }

    public func count(_ name: UsageEvent.Word, _ n: Int = 1, _ attributes: [String: UsageEvent.Value] = [:]) {
        guard n > 0 else { return }
        sink.value?(UsageEvent(name: name, value: Double(n), unit: .count, attributes: attributes))
    }
    public func measure(_ name: UsageEvent.Word, _ value: Double, _ unit: UsageEvent.Unit, _ attributes: [String: UsageEvent.Value] = [:]) {
        guard value.isFinite, value >= 0 else { return }
        sink.value?(UsageEvent(name: name, value: value, unit: unit, attributes: attributes))
    }
}

/// Who started a take.
public enum TakeStarter: String, CaseIterable, Sendable { case app, agent }
