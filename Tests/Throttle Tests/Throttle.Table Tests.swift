import Random
import Testing
import Throttle

extension `Throttle Tests` {
    @Suite
    struct `A table keeps many keys and forgets the idle ones` {}
}

extension `Throttle Tests`.`A table keeps many keys and forgets the idle ones` {
    static func limits() throws -> [Throttle] {
        try [Throttle(5, per: .seconds(60)), Throttle(100, per: .seconds(3600), burst: 20)]
    }

    @Test(arguments: [UInt64](0..<16))
    func `forgetting idle keys changes no decision`(seed: UInt64) throws {
        let limits = try Self.limits()
        let backoff = try Throttle.Backoff(first: .seconds(1), ceiling: .seconds(60))
        let horizon = Duration.seconds(720).attoseconds
        var dice = Random.Splitmix64(dice: seed)
        var table = Throttle.Table<Int, Moment>(limits, backoff: backoff)
        var kept: [Int: Throttle.State<Moment>] = [:]
        var now = Int128(0)
        var peak = 0
        var step = 0
        for _ in 0..<4000 {
            step += 1
            switch Int.random(in: 0..<40, using: &dice) {
            case 0: now += horizon * Int128(Int.random(in: 1...3, using: &dice))
            case 1...4: now += Int128.random(in: 0...horizon / 4, using: &dice)
            case 5...9: break
            default: now += Int128.random(in: 0...Duration.seconds(20).attoseconds, using: &dice)
            }
            let recent = step / 40
            let key = Bool.random(using: &dice) ? recent + Int.random(in: 0..<4, using: &dice) : Int.random(in: 0...recent, using: &dice)
            let instant = Moment(now)
            var state = kept[key] ?? Throttle.State(limits, backoff: backoff)
            switch Int.random(in: 0..<25, using: &dice) {
            case 0, 1:
                #expect(table.penalise(key, at: instant) == state.penalise(at: instant))

            case 2:
                table.forgive(key)
                state.forgive()

            case 3, 4:
                let until = Moment(now + Int128.random(in: 0...horizon * 2, using: &dice))
                table.hold(key, until: until, at: instant)
                state.hold(until: until, at: instant)

            default:
                let cost = Cardinal(UInt(Int.random(in: 0...6, using: &dice)))
                #expect(table.attempt(cost, for: key, at: instant) == state.attempt(cost, at: instant))
            }
            kept[key] = state
            peak = max(peak, table.count)
        }
        #expect(peak < kept.count)
        #expect(table.count <= kept.count)
        now += horizon * 4
        #expect(table.attempt(0, for: 0, at: Moment(now)).remaining == 5)
        now += horizon
        #expect(table.attempt(0, for: 0, at: Moment(now)).remaining == 5)
        #expect(table.count == 0)
    }

    @Test
    func `a table holds only the keys of its last two spans, however many it has seen`() throws {
        var table = Throttle.Table<Int, Moment>(try Self.limits())
        let step = Duration.milliseconds(720).attoseconds
        var peak = 0
        for key in Array(0..<100_000) {
            #expect(table.attempt(for: key, at: Moment(Int128(key) * step)).remaining == 4)
            peak = max(peak, table.count)
        }
        #expect(peak <= 2002)
        #expect(peak >= 1000)
    }

    @Test
    func `a key that was only read or refused is not kept`() throws {
        var table = Throttle.Table<String, Moment>(try Self.limits())
        #expect(table.attempt(0, for: "read", at: Moment(0)).admitted)
        #expect(table.attempt(6, for: "refused", at: Moment(0)).verdict == .impossible)
        table.forgive("unknown")
        table.hold("past", until: Moment(0), at: Moment(1))
        #expect(table.count == 0)
        #expect(table.attempt(for: "kept", at: Moment(1)).admitted)
        #expect(table.count == 1)
    }

    @Test
    func `a held key stays refused past the forgetting span, with no backoff`() throws {
        var table = Throttle.Table<String, Moment>(try Self.limits())
        let until = Moment(Duration.seconds(2000).attoseconds)
        table.hold("key", until: until, at: Moment(0))
        #expect(table.attempt(for: "key", at: until.before).verdict == .refused(retry: until))
        #expect(table.attempt(for: "key", at: until).admitted)
    }

    @Test
    func `a table never goes back in time`() throws {
        var table = Throttle.Table<String, Moment>(try Self.limits())
        let late = Moment(Duration.seconds(100).attoseconds)
        #expect(table.attempt(5, for: "key", at: late).admitted)
        let again = table.attempt(for: "key", at: Moment(0))
        #expect(again.verdict == .refused(retry: late.advanced(by: .seconds(12))))
        #expect(again == table.attempt(for: "key", at: late))
    }

    @Test
    func `a held key stays refused while the idle keys around it are forgotten`() throws {
        var table = Throttle.Table<String, Moment>(try Self.limits())
        let until = Moment(Duration.seconds(10_000).attoseconds)
        table.hold("key", until: until, at: Moment(0))
        for step in [3700, 7400] as [Int64] {
            #expect(table.attempt(for: "other", at: Moment(Duration.seconds(step).attoseconds)).admitted)
        }
        #expect(table.attempt(for: "key", at: Moment(Duration.seconds(7500).attoseconds)).verdict == .refused(retry: until))
        table.hold("key", until: Moment(.max), at: until)
        #expect(table.attempt(for: "key", at: Moment(.max)).verdict == .refused(retry: Moment(.max)))
    }

    @Test
    func `the furthest hold keeps a key and its strikes, with the longest backoff`() throws {
        let most = Duration(attoseconds: .max / 4)
        var table = Throttle.Table<String, Moment>([], backoff: try Throttle.Backoff(first: most, ceiling: most))
        #expect(table.penalise("key", at: Moment(0)) == Moment(most.attoseconds))
        table.hold("key", until: Moment(.max), at: Moment(1))
        #expect(table.penalise("key", at: Moment(.max)) == Moment(.max))
        #expect(table.attempt(for: "key", at: Moment(.max)).verdict == .refused(retry: Moment(.max)))
        #expect(table.count == 1)
    }

    @Test
    func `a forgiven key starts its strikes again, and a strike without a backoff holds nobody`() throws {
        let backoff = try Throttle.Backoff(first: .seconds(1), ceiling: .seconds(60))
        var table = Throttle.Table<String, Moment>([], backoff: backoff)
        #expect(table.penalise("key", at: Moment(0)) == Moment(Duration.seconds(1).attoseconds))
        #expect(table.penalise("key", at: Moment(0)) == Moment(Duration.seconds(2).attoseconds))
        table.forgive("key")
        let later = Moment(Duration.seconds(2).attoseconds)
        #expect(table.penalise("key", at: later) == Moment(Duration.seconds(3).attoseconds))
        var plain = Throttle.Table<String, Moment>(try Self.limits())
        #expect(plain.penalise("key", at: Moment(0)) == nil)
        #expect(plain.count == 0)
    }

    @Test
    func `a hold that ends as it starts keeps no key`() throws {
        var table = Throttle.Table<String, Moment>(try Self.limits())
        table.hold("key", until: Moment(0), at: Moment(0))
        #expect(table.count == 0)
    }
}
