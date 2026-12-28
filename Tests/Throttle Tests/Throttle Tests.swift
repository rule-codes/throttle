import Random
import Rational
import Testing
import Throttle

enum `Throttle Tests` {}

extension `Throttle Tests` {
    @Suite
    struct `A limit admits a rate and a burst, exactly` {}
}

extension `Throttle Tests`.`A limit admits a rate and a burst, exactly` {
    static func limits() throws -> [Throttle] {
        try [
            Throttle(5, per: .seconds(60)),
            Throttle(100, per: .seconds(3600), burst: 20),
            Throttle(3, per: .seconds(1), burst: 2),
            Throttle(7, per: .seconds(5), burst: 1),
            Throttle(30000, per: .seconds(1001), burst: 7),
            Throttle(1_000_000_007, per: .seconds(1), burst: 3),
            Throttle(1000, per: Duration(attoseconds: 7), burst: 4),
        ]
    }

    @Test
    func `only positive terms that fit make a limit, and equal fractions are equal limits`() throws {
        #expect(throws: Throttle.Error.nonpositive) { try Throttle(0, per: .seconds(1)) }
        #expect(throws: Throttle.Error.nonpositive) { try Throttle(1, per: .zero) }
        #expect(throws: Throttle.Error.nonpositive) { try Throttle(1, per: .seconds(-1)) }
        #expect(throws: Throttle.Error.nonpositive) { try Throttle(1, per: .seconds(1), burst: 0) }
        #expect(throws: Throttle.Error.overflow) { try Throttle(1, per: .seconds(1_000_000_000_000), burst: .max) }
        #expect(throws: Throttle.Error.overflow) { try Throttle(.max, per: .seconds(1)) }
        #expect(throws: Throttle.Error.overflow) { try Throttle(1, per: Duration(attoseconds: .max / 4 + 1)) }
        #expect(try Throttle(1, per: Duration(attoseconds: .max / 4)).recovery == Duration(attoseconds: .max / 4))
        #expect(try Throttle(Cardinal(UInt(Int.max)), per: .seconds(1), burst: 1).recovery == Duration(attoseconds: 1))
        #expect(try Throttle(60, per: .seconds(2), burst: 5) == Throttle(30, per: .seconds(1), burst: 5))
        #expect(try Throttle(60, per: .seconds(2), burst: 5) != Throttle(30, per: .seconds(1), burst: 6))
        #expect(try Throttle(5, per: .seconds(60)).burst == 5)
        #expect(try Throttle(60, per: .seconds(2)).count == 3)
        #expect(try Throttle(60, per: .seconds(2)).period == .milliseconds(100))
        #expect(try Throttle(30000, per: .seconds(1001), burst: 2).count == 3)
        #expect(try Throttle(30000, per: .seconds(1001), burst: 2).period == .milliseconds(100) + .microseconds(100))
        #expect(try Throttle(5, per: .seconds(60)).recovery == .seconds(60))
        #expect(try Throttle(3, per: .seconds(1), burst: 1).recovery == Duration(attoseconds: 333_333_333_333_333_334))
    }

    @Test(arguments: try limits(), [UInt64](0..<6))
    func `a limit decides as its law does, and says to the attosecond what remains, when it is full and when to retry`(
        limit: Throttle,
        seed: UInt64
    ) throws {
        var dice = Random.Splitmix64(dice: seed)
        var bucket = try Bucket(limit)
        var state = Throttle.State<Moment>([limit])
        for (instant, cost) in dice.arrivals(250, under: limit) {
            Self.expect(state.attempt(Cardinal(UInt(cost)), at: instant), of: cost, at: instant, under: limit, in: &bucket)
        }
    }

    static func expect(
        _ decision: Throttle.Decision<Moment>,
        of cost: Int,
        at instant: Moment,
        under limit: Throttle,
        in bucket: inout Bucket
    ) {
        let lawful = bucket.admits(cost, at: instant)
        if lawful { bucket.consume(cost, at: instant) }
        #expect(decision.admitted == lawful)
        #expect(Integer(Int(clamping: decision.remaining)) == bucket.remaining(at: instant))
        #expect(bucket.owed(at: decision.full) == .zero)
        #expect(decision.full == instant || bucket.owed(at: decision.full.before) > .zero)
        switch decision.verdict {
        case .admitted:
            break

        case .refused(let retry):
            #expect(retry > instant)
            #expect(bucket.admits(cost, at: retry))
            #expect(!bucket.admits(cost, at: retry.before))

        case .impossible:
            #expect(Cardinal(UInt(cost)) > limit.burst)
        }
    }

    static let reach = Int128.max / 4

    static func extremes() throws -> [Throttle] {
        try [
            Throttle(1, per: Duration(attoseconds: reach)),
            Throttle(3, per: Duration(attoseconds: reach / 3), burst: 2),
            Throttle(Cardinal(UInt(Int.max)), per: .seconds(1)),
            Throttle(Cardinal(UInt(Int.max)), per: .seconds(4), burst: 1),
            Throttle(1, per: Duration(attoseconds: 1), burst: Cardinal(UInt(Int.max))),
        ]
    }

    @Test(arguments: try extremes(), [UInt64](0..<4))
    func `the largest limits decide as their law does, up to the furthest instant a table tells apart`(
        limit: Throttle,
        seed: UInt64
    ) throws {
        var dice = Random.Splitmix64(dice: seed)
        var bucket = try Bucket(limit)
        var state = Throttle.State<Moment>([limit])
        let between = (0..<60).map { _ in Int128.random(in: 0...Self.reach, using: &dice) }
        let near = (0..<20).map { _ in Int128.random(in: 0...limit.period.attoseconds, using: &dice) }
        for offset in ([0, 0, 1, Self.reach - 1, Self.reach, Self.reach] + between + near).sorted() {
            let burst = Int(clamping: limit.burst)
            let cost = [0, 1, burst / 2, burst - 1, burst].randomElement(using: &dice) ?? 1
            Self.expect(state.attempt(Cardinal(UInt(cost)), at: Moment(offset)), of: cost, at: Moment(offset), under: limit, in: &bucket)
        }
    }

    @Test
    func `an instant further off than a limit can count from is read as the furthest, so a key never gets more`() throws {
        let limit = try Throttle(2, per: .seconds(10))
        var state = Throttle.State<Moment>([limit])
        #expect(state.attempt(2, at: Moment(0)).admitted)
        let late = state.attempt(2, at: Moment(.max))
        #expect(late.admitted)
        #expect(late.full == Moment(Self.reach + limit.recovery.attoseconds))
        #expect(state.attempt(at: Moment(.max)).verdict == .refused(retry: Moment(Self.reach + limit.recovery.attoseconds / 2)))
        #expect(state.attempt(at: Moment(-.max)).verdict == .refused(retry: Moment(Self.reach + limit.recovery.attoseconds / 2)))
    }

    @Test(arguments: try limits(), [UInt64](0..<6))
    func `over any stretch of time a key is admitted at most the rate times its length, and the burst`(
        limit: Throttle,
        seed: UInt64
    ) throws {
        var dice = Random.Splitmix64(dice: seed)
        var state = Throttle.State<Moment>([limit])
        let rate = try Bucket(limit).rate
        let burst = Rational(Int(clamping: limit.burst))
        let admitted = dice.arrivals(250, under: limit).filter { state.attempt(Cardinal(UInt($0.cost)), at: $0.instant).admitted }
        #expect(admitted.count > 25)
        var total = 0
        var least: Rational?
        let excesses = admitted.filter { arrival in
            let paid = rate * arrival.instant.exact
            let before = Rational(total) - paid
            let floor = least.map { min($0, before) } ?? before
            least = floor
            total += arrival.cost
            return Rational(total) - paid - floor > burst
        }
        #expect(excesses.isEmpty)
    }

    @Test(arguments: try limits().dropLast())
    func `a key that takes each unit as soon as it may gets the whole bound, so the limit is no stricter than its law`(
        limit: Throttle
    ) throws {
        var state = Throttle.State<Moment>([limit])
        let rate = try Bucket(limit).rate
        let start = Moment(12_345)
        var now = start
        var total = Integer.zero
        var waited = false
        for _ in 0..<200 {
            switch state.attempt(at: now).verdict {
            case .admitted:
                total += 1
                let earned: Integer = (rate * (now.exact - start.exact)).floor
                #expect(total <= earned + Integer(Int(clamping: limit.burst)))
                #expect(!waited || total == earned + Integer(Int(clamping: limit.burst)))

            case .refused(let retry):
                waited = true
                now = retry

            case .impossible:
                Issue.record("one unit is never above a burst")
            }
        }
        #expect(total > 90)
    }

    @Test(arguments: try limits())
    func `a key that was idle has its full burst back at the instant the decision named, and not before`(limit: Throttle) {
        var state = Throttle.State<Moment>([limit])
        let spent = state.attempt(limit.burst, at: Moment(0))
        #expect(spent.admitted)
        #expect(spent.remaining == 0)
        #expect(spent.full == Moment(limit.recovery.attoseconds))
        var early = state
        #expect(early.attempt(limit.burst, at: spent.full.before).verdict == .refused(retry: spent.full))
        #expect(state.attempt(0, at: spent.full).remaining == limit.burst)
        #expect(state.attempt(limit.burst, at: spent.full).admitted)
    }

    @Test
    func `a refusal consumes nothing, a cost of nothing only reads, and a cost above the burst is never admitted`() throws {
        let limit = try Throttle(5, per: .seconds(60))
        var state = Throttle.State<Moment>([limit])
        #expect(state.attempt(3, at: Moment(0)).remaining == 2)
        #expect(state.attempt(3, at: Moment(0)).verdict == .refused(retry: Moment(Duration.seconds(12).attoseconds)))
        #expect(state.attempt(3, at: Moment(0)).remaining == 2)
        #expect(state.attempt(0, at: Moment(0)) == state.attempt(0, at: Moment(0)))
        #expect(state.attempt(0, at: Moment(0)).admitted)
        #expect(state.attempt(6, at: Moment(0)).verdict == .impossible)
        #expect(state.attempt(2, at: Moment(0)).remaining == 0)
        #expect(state.attempt(2, at: Moment(0)).full == Moment(Duration.seconds(60).attoseconds))
        #expect(Throttle.State<Moment>([]).limits.isEmpty)
        var free = Throttle.State<Moment>([])
        let unbounded = free.attempt(.max, at: Moment(0))
        #expect(unbounded.admitted)
        #expect(unbounded.remaining == .max)
        #expect(unbounded.full == Moment(0))
    }
}
