public import Cardinal

extension Throttle {
    public struct Backoff: Hashable, Sendable {
        public let first: Duration

        public let ceiling: Duration

        public init(first: Duration, ceiling: Duration) throws(Throttle.Error) {
            guard first > .zero else { throw .nonpositive }
            guard ceiling >= first else { throw .inverted }
            guard ceiling.attoseconds <= Throttle.reach else { throw .overflow }
            self.first = first
            self.ceiling = ceiling
        }
    }
}

extension Throttle.Backoff {
    public func delay(after strikes: Cardinal) -> Duration {
        guard strikes > .zero else { return .zero }
        let doublings = Int(clamping: strikes) &- 1
        guard doublings < 126 else { return ceiling }
        let scaled = first.attoseconds.multipliedReportingOverflow(by: Int128(1) << Int128(doublings))
        return scaled.overflow ? ceiling : min(Duration(attoseconds: scaled.partialValue), ceiling)
    }
}
