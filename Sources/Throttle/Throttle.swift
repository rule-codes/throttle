public import Cardinal

public struct Throttle: Hashable, Sendable {
    @usableFromInline
    let units: Int

    @usableFromInline
    let span: Int128

    @usableFromInline
    let most: Int

    @usableFromInline
    let window: Int128

    public init(_ count: Cardinal, per period: Duration, burst: Cardinal? = nil) throws(Error) {
        let most = burst ?? count
        guard count > .zero, period > .zero, most > .zero else { throw .nonpositive }
        guard let whole = Int(exactly: count), let ceiling = Int(exactly: most) else { throw .overflow }
        let common = max(Self.divisor(Int128(whole), period.attoseconds), 1)
        let span = period.attoseconds / common
        let window = span.multipliedReportingOverflow(by: Int128(ceiling))
        guard !window.overflow, window.partialValue <= Self.reach else { throw .overflow }
        self.units = Int(truncatingIfNeeded: Int128(whole) / common)
        self.span = span
        self.most = ceiling
        self.window = window.partialValue
    }
}

extension Throttle {
    public var burst: Cardinal { Cardinal(UInt(most)) }

    public var count: Cardinal { Cardinal(UInt(truncatingIfNeeded: units)) }

    public var period: Duration { Duration(attoseconds: span) }

    public var recovery: Duration { Duration(attoseconds: split(window &+ Int128(units) &- 1).steps) }
}

extension Throttle {
    @inlinable
    static var reach: Int128 { .max / 4 }

    @inlinable
    static func elapsed<Instant: InstantProtocol>(from origin: Instant, to instant: Instant) -> Int128 where Instant.Duration == Duration {
        origin.duration(to: instant).attoseconds
    }

    @inlinable
    static func present<Instant: InstantProtocol>(from origin: Instant, at instant: Instant) -> Int128 where Instant.Duration == Duration {
        min(max(elapsed(from: origin, to: instant), -reach), reach)
    }

    @inlinable
    static func instant<Instant: InstantProtocol>(from origin: Instant, after elapsed: Int128) -> Instant where Instant.Duration == Duration {
        origin.advanced(by: Duration(attoseconds: elapsed))
    }

    static func divisor(_ first: Int128, _ second: Int128) -> Int128 {
        second == 0 ? first : divisor(second, first % second)
    }

    @inlinable
    func split(_ value: Int128) -> (steps: Int128, part: Int128) {
        if units == 1 { return (value, 0) }
        let (steps, part) = value.quotientAndRemainder(dividingBy: Int128(units))
        return (steps, part)
    }

    @inlinable
    func base(_ stamp: Stamp, at now: Int128) -> (stamp: Stamp, lead: Int128) {
        let lead = stamp.instant &- now
        return if lead > 0 || (lead == 0 && stamp.part > 0) { (stamp, lead) } else { (Stamp(instant: now), 0) }
    }

    @inlinable
    func admits(_ cost: Int, at now: Int128, given stamp: Stamp) -> Bool {
        guard cost <= most else { return false }
        let (from, lead) = base(stamp, at: now)
        let slack = window &- Int128(cost) &* span &- Int128(from.part)
        return slack >= 0 && lead <= split(slack).steps
    }

    @inlinable
    func take(_ cost: Int, at now: Int128, from stamp: inout Stamp) -> (remaining: Int, full: Int128) {
        let (from, lead) = base(stamp, at: now)
        let total = Int128(from.part) &+ Int128(cost) &* span
        let (steps, part) = split(total)
        let next = Stamp(instant: from.instant &+ steps, part: Int64(truncatingIfNeeded: part))
        if cost > 0 { stamp = next }
        return (fit(window &- lead &* Int128(units) &- total), part > 0 ? next.instant &+ 1 : next.instant)
    }

    @inlinable
    func read(_ cost: Int, at now: Int128, given stamp: Stamp) -> (remaining: Int, full: Int128, retry: Int128?) {
        let (from, lead) = base(stamp, at: now)
        let room = window &- Int128(from.part)
        let left = room >= 0 && lead <= split(room).steps ? fit(room &- lead &* Int128(units)) : 0
        let full = from.part > 0 ? from.instant &+ 1 : from.instant
        guard cost <= most else { return (left, full, nil) }
        let spare = room &- Int128(cost) &* span
        let (back, rest) = split(spare)
        return (left, full, max(now, from.instant &- back &+ (rest < 0 ? 1 : 0)))
    }

    @inlinable
    func fit(_ room: Int128) -> Int {
        guard let near = UInt64(exactly: room), let step = UInt64(exactly: span) else { return Int(truncatingIfNeeded: room / span) }
        return Int(truncatingIfNeeded: near / step)
    }
}

extension Throttle {
    @inlinable
    static func decide(_ cost: Int, at now: Int128, under limits: [Self], in stamps: inout Ledger, from offset: Int) -> Reading {
        let held = stamps[offset].instant
        var admitted = held <= now
        for index in limits.indices where admitted {
            admitted = limits[index].admits(cost, at: now, given: stamps[offset &+ 1 &+ index])
        }
        var remaining = Int.max
        var full = now
        var retry: Int128? = max(held, now)
        for index in limits.indices {
            if admitted {
                let after = limits[index].take(cost, at: now, from: &stamps[offset &+ 1 &+ index])
                remaining = min(remaining, after.remaining)
                full = max(full, after.full)
            } else {
                let seen = limits[index].read(cost, at: now, given: stamps[offset &+ 1 &+ index])
                remaining = min(remaining, seen.remaining)
                full = max(full, seen.full)
                retry = seen.retry.flatMap { later in retry.map { max($0, later) } }
            }
        }
        return Reading(admitted: admitted, changed: admitted && cost > 0, remaining: remaining, full: full, retry: retry)
    }

    @inlinable
    static func bar(until instant: Int128, at now: Int128, under backoff: Backoff?, in stamps: inout Ledger, from offset: Int) -> Bool {
        guard instant > now, instant > stamps[offset].instant else { return false }
        stamps[offset] = Stamp(instant: instant, part: strikes(at: now, under: backoff, given: stamps[offset]))
        return true
    }

    @inlinable
    static func strikes(at now: Int128, under backoff: Backoff?, given stamp: Stamp) -> Int64 {
        guard let backoff, now &- min(now, stamp.instant) < backoff.ceiling.attoseconds else { return 0 }
        return stamp.part
    }

    @inlinable
    static func strike(at now: Int128, under backoff: Backoff, in stamps: inout Ledger, from offset: Int) -> Int128 {
        let count = min(strikes(at: now, under: backoff, given: stamps[offset]), Int64.max - 1) + 1
        let until = max(stamps[offset].instant, now &+ backoff.delay(after: Cardinal(UInt(truncatingIfNeeded: count))).attoseconds)
        stamps[offset] = Stamp(instant: until, part: count)
        return until
    }
}
