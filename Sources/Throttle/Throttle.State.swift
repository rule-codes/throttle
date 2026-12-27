public import Cardinal

extension Throttle {
    public struct State<Instant: InstantProtocol>: Sendable where Instant.Duration == Duration {
        public let limits: [Throttle]

        public let backoff: Backoff?

        @usableFromInline
        var origin: Instant?

        @usableFromInline
        var stamps = Ledger()

        public init(_ limits: [Throttle], backoff: Backoff? = nil) {
            self.limits = limits
            self.backoff = backoff
        }
    }
}

extension Throttle.State {
    @inlinable
    public mutating func attempt(_ cost: Cardinal = .one, at instant: Instant) -> Throttle.Decision<Instant> {
        let (origin, now) = start(at: instant)
        let reading = Throttle.decide(Int(clamping: cost), at: now, under: limits, in: &stamps, from: 0)
        return Throttle.Decision(reading, from: origin, unlimited: limits.isEmpty)
    }

    @inlinable
    public mutating func hold(until instant: Instant, at now: Instant) {
        let (origin, now) = start(at: now)
        let until = Throttle.elapsed(from: origin, to: instant)
        _ = Throttle.bar(until: until, at: now, under: backoff, in: &stamps, from: 0)
    }

    @inlinable
    @discardableResult
    public mutating func penalise(at instant: Instant) -> Instant? {
        guard let backoff else { return nil }
        let (origin, now) = start(at: instant)
        let until = Throttle.strike(at: now, under: backoff, in: &stamps, from: 0)
        return Throttle.instant(from: origin, after: until)
    }

    @inlinable
    public mutating func forgive() {
        if origin != nil { stamps[0].part = 0 }
    }

    @inlinable
    mutating func start(at instant: Instant) -> (origin: Instant, now: Int128) {
        if let origin { return (origin, Throttle.present(from: origin, at: instant)) }
        origin = instant
        stamps.reserve(limits.count + 1)
        stamps.append(limits, at: 0)
        return (instant, 0)
    }
}
