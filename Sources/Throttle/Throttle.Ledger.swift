extension Throttle {
    @usableFromInline
    struct Ledger: Sendable {
        @usableFromInline
        var stamps: [Stamp] = []

        @inlinable
        init() {}
    }
}

extension Throttle.Ledger {
    @inlinable
    var count: Int { stamps.count }

    @inlinable
    subscript(_ place: Int) -> Throttle.Stamp {
        get { stamps[place] }
        _modify { yield &stamps[place] }
    }

    @inlinable
    mutating func reserve(_ count: Int) { stamps.reserveCapacity(count) }

    @inlinable
    mutating func append(_ limits: [Throttle], at instant: Int128) {
        stamps.append(Throttle.Stamp(instant: instant))
        for _ in limits { stamps.append(Throttle.Stamp(instant: instant)) }
    }

    @inlinable
    mutating func append(_ limits: [Throttle], of other: Self, from place: Int) {
        stamps.append(other[place])
        for index in limits.indices { stamps.append(other[place &+ 1 &+ index]) }
    }

    @inlinable
    mutating func cut(to count: Int) {
        while stamps.count > count { _ = stamps.popLast() }
    }
}
