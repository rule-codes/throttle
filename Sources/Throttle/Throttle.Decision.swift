public import Cardinal

extension Throttle {
    public struct Decision<Instant: InstantProtocol>: Hashable, Sendable {
        public let verdict: Verdict<Instant>

        public let remaining: Cardinal

        public let full: Instant

        @inlinable
        init(_ reading: Reading, from origin: Instant, unlimited: Bool) where Instant.Duration == Duration {
            self.verdict =
                if reading.admitted {
                    .admitted
                } else if let retry = reading.retry {
                    .refused(retry: Throttle.instant(from: origin, after: retry))
                } else {
                    .impossible
                }
            self.remaining = unlimited ? .max : Cardinal(UInt(truncatingIfNeeded: reading.remaining))
            self.full = Throttle.instant(from: origin, after: reading.full)
        }
    }
}

extension Throttle.Decision {
    @inlinable
    public var admitted: Bool {
        switch verdict {
        case .admitted: true
        case .refused, .impossible: false
        }
    }
}
