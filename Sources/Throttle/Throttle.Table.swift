public import Cardinal

extension Throttle {
    public struct Table<Key: Hashable, Instant: InstantProtocol> where Instant.Duration == Duration {
        public let limits: [Throttle]

        public let backoff: Backoff?

        @usableFromInline
        let horizon: Int128

        @usableFromInline
        var index: [Key: Int] = [:]

        @usableFromInline
        var stamps = Ledger()

        @usableFromInline
        var former: [Key: Int] = [:]

        @usableFromInline
        var relics = Ledger()

        @usableFromInline
        var carried = 0

        @usableFromInline
        var origin: Instant?

        @usableFromInline
        var latest: Int128 = 0

        @usableFromInline
        var due: Int128

        public init(_ limits: [Throttle], backoff: Backoff? = nil) {
            self.limits = limits
            self.backoff = backoff
            self.horizon = limits.reduce((backoff?.ceiling.attoseconds ?? 0) &* 2) { max($0, $1.recovery.attoseconds) }
            self.due = horizon
        }
    }
}

extension Throttle.Table: Sendable where Key: Sendable {}

extension Throttle.Table {
    @inlinable
    public mutating func attempt(_ cost: Cardinal = .one, for key: Key, at instant: Instant) -> Throttle.Decision<Instant> {
        let (origin, now) = settle(instant)
        let limits = limits
        let reading = update(key, at: now) { stamps, offset in
            let reading = Throttle.decide(Int(clamping: cost), at: now, under: limits, in: &stamps, from: offset)
            return (reading, reading.changed)
        }
        return Throttle.Decision(reading, from: origin, unlimited: limits.isEmpty)
    }

    @inlinable
    public mutating func hold(_ key: Key, until instant: Instant, at now: Instant) {
        let (origin, now) = settle(now)
        let until = Throttle.elapsed(from: origin, to: instant)
        let backoff = backoff
        let held = update(key, at: now) { stamps, offset in
            let changed = Throttle.bar(until: until, at: now, under: backoff, in: &stamps, from: offset)
            return (changed, changed)
        }
        if held {
            let end = until.addingReportingOverflow(backoff?.ceiling.attoseconds ?? 0)
            due = end.overflow ? .max : max(due, end.partialValue)
        }
    }

    @inlinable
    @discardableResult
    public mutating func penalise(_ key: Key, at instant: Instant) -> Instant? {
        guard let backoff else { return nil }
        let (origin, now) = settle(instant)
        let until = update(key, at: now) { stamps, offset in
            (Throttle.strike(at: now, under: backoff, in: &stamps, from: offset), true)
        }
        return Throttle.instant(from: origin, after: until)
    }

    @inlinable
    public mutating func forgive(_ key: Key) {
        update(key, at: latest) { stamps, offset in
            let struck = stamps[offset].part != 0
            stamps[offset].part = 0
            return ((), struck)
        }
    }

    @inlinable
    public var count: Int { index.count + former.count - carried }
}

extension Throttle.Table {
    @inlinable
    @inline(__always)
    mutating func settle(_ instant: Instant) -> (origin: Instant, now: Int128) {
        guard let origin else {
            self.origin = instant
            return (instant, 0)
        }
        let now = min(max(latest, Throttle.elapsed(from: origin, to: instant)), Throttle.reach)
        latest = now
        if now >= due { turn(at: now) }
        return (origin, now)
    }

    @inlinable
    mutating func turn(at now: Int128) {
        former = index
        relics = stamps
        index = Dictionary(minimumCapacity: former.count)
        stamps = Throttle.Ledger()
        stamps.reserve(relics.count)
        carried = 0
        due = now &+ horizon
    }

    @inlinable
    @inline(__always)
    mutating func update<Result>(
        _ key: Key,
        at now: Int128,
        _ body: (inout Throttle.Ledger, Int) -> (result: Result, changed: Bool)
    ) -> Result {
        if let offset = index[key] { return body(&stamps, offset).result }
        let offset = stamps.count
        let old = former[key]
        if let old {
            stamps.append(limits, of: relics, from: old)
        } else {
            stamps.append(limits, at: now)
        }
        let outcome = body(&stamps, offset)
        if outcome.changed {
            index[key] = offset
            if old != nil { carried += 1 }
        } else {
            stamps.cut(to: offset)
        }
        return outcome.result
    }
}
