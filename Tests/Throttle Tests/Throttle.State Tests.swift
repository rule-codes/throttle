import Random
import Testing
import Throttle

extension `Throttle Tests` {
    @Suite
    struct `A key under several limits, holds and strikes` {}
}

extension `Throttle Tests`.`A key under several limits, holds and strikes` {
    static func second(_ count: Int64) -> Moment { Moment(Duration.seconds(count).attoseconds) }

    @Test(arguments: [UInt64](0..<12))
    func `several limits admit only when every one admits, and then consume from all or from none`(seed: UInt64) throws {
        let limits = try [
            Throttle(5, per: .seconds(60)),
            Throttle(12, per: .seconds(600), burst: 9),
            Throttle(3, per: .seconds(7), burst: 4),
        ]
        var dice = Random.Splitmix64(dice: seed)
        var joint = Throttle.State<Moment>(limits)
        var alone = limits.map { Throttle.State<Moment>([$0]) }
        var blockers: Set<Int> = []
        for (instant, cost) in dice.arrivals(300, under: limits[Int(seed) % 3]) {
            let units = Cardinal(UInt(cost))
            let trials = alone.map { state in
                var copy = state
                return copy.attempt(units, at: instant)
            }
            let lawful = trials.allSatisfy { $0.admitted }
            let decision = joint.attempt(units, at: instant)
            #expect(decision.admitted == lawful)
            let settled = alone.indices.map { alone[$0].attempt(lawful ? units : 0, at: instant) }
            #expect(decision.remaining == settled.map { $0.remaining }.min())
            #expect(decision.full == settled.map { $0.full }.max())
            guard !lawful else { continue }
            blockers.formUnion(trials.indices.filter { !trials[$0].admitted })
            let retries = trials.map { trial in
                switch trial.verdict {
                case .admitted: Optional(instant)
                case .refused(let retry): Optional(retry)
                case .impossible: Optional<Moment>.none
                }
            }
            let expected: Throttle.Verdict<Moment> =
                retries.contains(nil) ? .impossible : .refused(retry: retries.compactMap { $0 }.max() ?? instant)
            #expect(decision.verdict == expected)
        }
        #expect(!blockers.isEmpty)
    }

    @Test
    func `five a minute and eight an hour: the hour refuses what the minute would admit, and the minute keeps its unit`() throws {
        let minute = try Throttle(5, per: .seconds(60))
        let hour = try Throttle(8, per: .seconds(3600))
        var both = Throttle.State<Moment>([minute, hour])
        var single = Throttle.State<Moment>([minute])
        #expect(both.attempt(5, at: Self.second(0)).admitted)
        #expect(single.attempt(5, at: Self.second(0)).admitted)
        #expect(both.attempt(at: Self.second(0)).verdict == .refused(retry: Self.second(12)))
        for step in [12, 24, 36] as [Int64] {
            #expect(both.attempt(at: Self.second(step)).admitted)
            #expect(single.attempt(at: Self.second(step)).admitted)
        }
        let refused = both.attempt(at: Self.second(48))
        #expect(refused.verdict == .refused(retry: Self.second(450)))
        #expect(refused.remaining == 0)
        #expect(refused.full == Self.second(3600))
        var minuteOnly = both
        #expect(single.attempt(0, at: Self.second(48)).remaining == 1)
        #expect(both.attempt(at: Self.second(450)).admitted)
        #expect(minuteOnly.attempt(2, at: Self.second(48)).verdict == .refused(retry: Self.second(900)))
    }

    @Test
    func `a hold refuses until its instant, consumes nothing, and never shortens a longer one`() throws {
        var state = Throttle.State<Moment>([try Throttle(2, per: .seconds(10))])
        state.hold(until: Self.second(30), at: Self.second(0))
        state.hold(until: Self.second(20), at: Self.second(1))
        state.hold(until: Self.second(1), at: Self.second(5))
        let held = state.attempt(at: Self.second(10))
        #expect(held.verdict == .refused(retry: Self.second(30)))
        #expect(held.remaining == 2)
        #expect(state.attempt(at: Self.second(30).before).verdict == .refused(retry: Self.second(30)))
        #expect(state.attempt(3, at: Self.second(10)).verdict == .impossible)
        #expect(state.attempt(2, at: Self.second(30)).admitted)
        state.hold(until: Self.second(31), at: Self.second(30))
        #expect(state.attempt(2, at: Self.second(30)).verdict == .refused(retry: Self.second(40)))
        #expect(state.attempt(0, at: Self.second(30)).verdict == .refused(retry: Self.second(31)))
    }

    @Test
    func `each strike in a row holds a key twice as long, up to the ceiling, until it is forgiven or stays free`() throws {
        let backoff = try Throttle.Backoff(first: .seconds(1), ceiling: .seconds(8))
        var state = Throttle.State<Moment>([], backoff: backoff)
        #expect(state.penalise(at: Self.second(0)) == Self.second(1))
        #expect(!state.attempt(at: Self.second(0)).admitted)
        #expect(state.penalise(at: Self.second(1)) == Self.second(3))
        #expect(state.penalise(at: Self.second(3)) == Self.second(7))
        #expect(state.penalise(at: Self.second(7)) == Self.second(15))
        #expect(state.penalise(at: Self.second(15)) == Self.second(23))
        #expect(state.penalise(at: Self.second(16)) == Self.second(24))
        #expect(state.attempt(at: Self.second(24).before).verdict == .refused(retry: Self.second(24)))
        #expect(state.attempt(at: Self.second(24)).admitted)
        var free = state
        #expect(state.penalise(at: Self.second(32).before) == Self.second(40).before)
        #expect(free.penalise(at: Self.second(32)) == Self.second(33))
        state.forgive()
        #expect(state.attempt(at: Self.second(33)).verdict == .refused(retry: Self.second(40).before))
        #expect(state.penalise(at: Self.second(40)) == Self.second(41))
    }

    @Test
    func `a backoff doubles from its first delay and stops at its ceiling`() throws {
        #expect(throws: Throttle.Error.nonpositive) { try Throttle.Backoff(first: .zero, ceiling: .seconds(1)) }
        #expect(throws: Throttle.Error.inverted) { try Throttle.Backoff(first: .seconds(2), ceiling: .seconds(1)) }
        let most = Duration(attoseconds: .max / 4)
        #expect(throws: Throttle.Error.overflow) {
            try Throttle.Backoff(first: .seconds(1), ceiling: most + Duration(attoseconds: 1))
        }
        #expect(try Throttle.Backoff(first: most, ceiling: most).delay(after: 1) == most)
        #expect(try Throttle.Backoff(first: Duration(attoseconds: 1), ceiling: most).delay(after: 125) == Duration(attoseconds: 1 << 124))
        #expect(try Throttle.Backoff(first: Duration(attoseconds: 1), ceiling: most).delay(after: 126) == most)
        let backoff = try Throttle.Backoff(first: .milliseconds(250), ceiling: .seconds(60))
        #expect(backoff.delay(after: 0) == .zero)
        #expect(backoff.delay(after: 1) == .milliseconds(250))
        #expect(backoff.delay(after: 4) == .seconds(2))
        #expect(backoff.delay(after: 8) == .seconds(32))
        #expect(backoff.delay(after: 9) == .seconds(60))
        #expect(backoff.delay(after: 100) == .seconds(60))
        #expect(backoff.delay(after: 200) == .seconds(60))
        #expect(backoff.delay(after: .max) == .seconds(60))
    }

    @Test
    func `a strike without a backoff holds nobody and names no instant`() throws {
        var state = Throttle.State<Moment>([try Throttle(2, per: .seconds(10))])
        #expect(state.penalise(at: Self.second(0)) == nil)
        #expect(state.attempt(2, at: Self.second(0)).admitted)
    }

    @Test
    func `the longest backoff and the furthest hold still decide`() throws {
        let most = Duration(attoseconds: .max / 4)
        var state = Throttle.State<Moment>([], backoff: try Throttle.Backoff(first: most, ceiling: most))
        #expect(state.penalise(at: Self.second(0)) == Moment(most.attoseconds))
        #expect(state.penalise(at: Moment(.max)) == Moment(most.attoseconds * 2))
        state.hold(until: Moment(.max), at: Self.second(0))
        #expect(state.attempt(at: Moment(-.max)).verdict == .refused(retry: Moment(.max)))
        #expect(state.penalise(at: Moment(-.max)) == Moment(.max))
    }

    @Test
    func `a hold that ends as it starts changes nothing, so strikes are forgotten when they would have been`() throws {
        let backoff = try Throttle.Backoff(first: .seconds(1), ceiling: .seconds(8))
        var state = Throttle.State<Moment>([], backoff: backoff)
        #expect(state.penalise(at: Self.second(0)) == Self.second(1))
        state.hold(until: Self.second(5), at: Self.second(5))
        #expect(state.penalise(at: Self.second(10)) == Self.second(11))
    }
}
