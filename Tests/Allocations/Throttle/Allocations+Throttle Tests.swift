#if (os(macOS) || os(Linux)) && !DEBUG
    import Benchmark
    import Throttle
    import Testing

    extension Allocations {
        typealias Instant = ContinuousClock.Instant

        static let limit: Throttle? = {
            do throws(Throttle.Error) {
                return try Throttle(5, per: .seconds(60), burst: 3)
            } catch {
                return nil
            }
        }()
        static let backoff: Throttle.Backoff? = {
            do throws(Throttle.Error) {
                return try Throttle.Backoff(first: .seconds(1), ceiling: .seconds(8))
            } catch {
                return nil
            }
        }()
        static let start = ContinuousClock.now
        static let state: Throttle.State<Instant> = {
            var state = Throttle.State<Instant>(Self.limit.map { [$0] } ?? [], backoff: Self.backoff)
            _ = state.attempt(at: Self.start)
            return state
        }()
        static let table: Throttle.Table<Int, Instant> = {
            var table = Throttle.Table<Int, Instant>(Self.limit.map { [$0] } ?? [], backoff: Self.backoff)
            _ = table.attempt(for: 1, at: Self.start)
            return table
        }()

        @Test
        func `Throttle init by hand`() {
            Self.record("Throttle.init(_:per:burst:)", expected: 0) {
                do throws(Throttle.Error) {
                    Benchmark.consume(try Throttle(5, per: .seconds(60), burst: 3))
                } catch {}
            }
        }

        @Test
        func `Throttle burst by hand`() {
            Self.record("Throttle.burst", expected: 0) { Benchmark.consume(Self.limit?.burst) }
        }

        @Test
        func `Throttle count by hand`() {
            Self.record("Throttle.count", expected: 0) { Benchmark.consume(Self.limit?.count) }
        }

        @Test
        func `Throttle period by hand`() {
            Self.record("Throttle.period", expected: 0) { Benchmark.consume(Self.limit?.period) }
        }

        @Test
        func `Throttle recovery by hand`() {
            Self.record("Throttle.recovery", expected: 0) { Benchmark.consume(Self.limit?.recovery) }
        }

        @Test
        func `Throttle Backoff init by hand`() {
            Self.record("Throttle.Backoff.init(first:ceiling:)", expected: 0) {
                do throws(Throttle.Error) {
                    Benchmark.consume(try Throttle.Backoff(first: .seconds(1), ceiling: .seconds(8)))
                } catch {}
            }
        }

        @Test
        func `Throttle Backoff delay by hand`() {
            Self.record("Throttle.Backoff.delay(after:)", expected: 0) { Benchmark.consume(Self.backoff?.delay(after: 3)) }
        }

        @Test
        func `Throttle State init by hand`() {
            let limits = Self.limit.map { [$0] } ?? []
            Self.record("Throttle.State.init(_:backoff:)", expected: 0) {
                Benchmark.consume(Throttle.State<Instant>(limits, backoff: Self.backoff))
            }
        }

        @Test
        func `Throttle State attempt by hand`() {
            var state = Self.state
            Self.record("Throttle.State.attempt(_:at:)", expected: 0) {
                Benchmark.consume(state.attempt(at: Self.start + .seconds(1)))
            }
        }

        @Test
        func `Throttle Decision admitted by hand`() {
            var state = Self.state
            let decision = state.attempt(at: Self.start + .seconds(1))
            Self.record("Throttle.Decision.admitted", expected: 0) { Benchmark.consume(decision.admitted) }
        }

        @Test
        func `Throttle State hold by hand`() {
            var state = Self.state
            Self.record("Throttle.State.hold(until:at:)", expected: 0) {
                state.hold(until: Self.start + .seconds(30), at: Self.start + .seconds(1))
                Benchmark.consume(state)
            }
        }

        @Test
        func `Throttle State penalise by hand`() {
            var state = Self.state
            Self.record("Throttle.State.penalise(at:)", expected: 0) {
                Benchmark.consume(state.penalise(at: Self.start + .seconds(1)))
            }
        }

        @Test
        func `Throttle State forgive by hand`() {
            var state = Self.state
            Self.record("Throttle.State.forgive()", expected: 0) {
                state.forgive()
                Benchmark.consume(state)
            }
        }

        @Test
        func `Throttle Table init by hand`() {
            let limits = Self.limit.map { [$0] } ?? []
            Self.record("Throttle.Table.init(_:backoff:)", expected: 0) {
                Benchmark.consume(Throttle.Table<Int, Instant>(limits, backoff: Self.backoff))
            }
        }

        @Test
        func `Throttle Table attempt by hand`() {
            var table = Self.table
            Self.record("Throttle.Table.attempt(_:for:at:)", expected: 0) {
                Benchmark.consume(table.attempt(for: 1, at: Self.start + .seconds(1)))
            }
        }

        @Test
        func `Throttle Table count by hand`() {
            Self.record("Throttle.Table.count", expected: 0) { Benchmark.consume(Self.table.count) }
        }

        @Test
        func `Throttle Table forgive by hand`() {
            var table = Self.table
            Self.record("Throttle.Table.forgive(_:)", expected: 0) {
                table.forgive(1)
                Benchmark.consume(table)
            }
        }

        @Test
        func `Throttle Table hold by hand`() {
            var table = Self.table
            Self.record("Throttle.Table.hold(_:until:at:)", expected: 0) {
                table.hold(1, until: Self.start + .seconds(30), at: Self.start + .seconds(1))
                Benchmark.consume(table)
            }
        }

        @Test
        func `Throttle Table penalise by hand`() {
            var table = Self.table
            Self.record("Throttle.Table.penalise(_:at:)", expected: 0) {
                Benchmark.consume(table.penalise(1, at: Self.start + .seconds(1)))
            }
        }
    }
#endif
