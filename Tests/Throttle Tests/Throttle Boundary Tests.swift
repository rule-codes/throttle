#if os(macOS) || os(Linux) || os(Windows)
    import Standard_Library_Extensions_Test_Support
    import Testing
    import Throttle

    extension `Throttle Tests` {
        @Suite
        struct `The distance between two instants, and each instant named, must fit their type` {}
    }

    extension `Throttle Tests`.`The distance between two instants, and each instant named, must fit their type` {
        @Test
        func `the longest distance between two instants is counted`() {
            var state = Throttle.State<Moment>([])
            #expect(state.attempt(at: Moment(-.max)).admitted)
            #expect(state.attempt(at: Moment(0)).admitted)
            state.hold(until: Moment(0), at: Moment(-.max))
            var table = Throttle.Table<Int, Moment>([])
            #expect(table.attempt(for: 1, at: Moment(-.max)).admitted)
            #expect(table.attempt(for: 1, at: Moment(0)).admitted)
        }

        @Test(.hang)
        func `one attosecond more stops the process`() async {
            await #expect(processExitsWith: .failure) {
                var state = Throttle.State<Moment>([])
                _ = state.attempt(at: Moment(.min))
                _ = state.attempt(at: Moment(0))
            }
            await #expect(processExitsWith: .failure) {
                var state = Throttle.State<Moment>([])
                state.hold(until: Moment(0), at: Moment(.min))
            }
            await #expect(processExitsWith: .failure) {
                var table = Throttle.Table<Int, Moment>([])
                _ = table.attempt(for: 1, at: Moment(.min))
                _ = table.attempt(for: 1, at: Moment(0))
            }
            await #expect(processExitsWith: .failure) {
                var table = Throttle.Table<Int, Moment>([])
                table.hold(1, until: Moment(0), at: Moment(.min))
            }
        }

        @Test(.hang)
        func `the last instant of the type is named, and one past it stops the process`() async throws {
            let limit = try Throttle(1, per: .seconds(1))
            var state = Throttle.State<Moment>([limit])
            #expect(state.attempt(at: Moment(.max - limit.period.attoseconds)).full == Moment(.max))
            await #expect(processExitsWith: .failure) {
                let limit = try Throttle(1, per: .seconds(1))
                var state = Throttle.State<Moment>([limit])
                _ = state.attempt(at: Moment(.max - limit.period.attoseconds + 1))
            }
        }
    }
#endif
