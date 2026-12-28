import Random
import Throttle

extension Random.Splitmix64 {
    init(dice seed: UInt64) { self.init(seed: seed &* Self.increment &+ 0x1234_5678_9ABC_DEF1) }

    mutating func arrivals(_ count: Int, under limit: Throttle) -> [(instant: Moment, cost: Int)] {
        let recovery = limit.recovery.attoseconds
        let burst = Int(clamping: limit.burst)
        let spacing = max(recovery / Int128(burst), 1)
        var now = Int128(Int.random(in: 0...1_000_000, using: &self))
        return (0..<count).map { _ in
            switch Int.random(in: 0..<10, using: &self) {
            case 0, 1: break
            case 2: now += Int128(Int.random(in: 1...3, using: &self))
            case 3: now += spacing
            case 4: now += max(0, spacing + Int128(Int.random(in: -2...2, using: &self)))
            case 5: now += recovery * 2
            case 6: now += max(0, recovery + Int128(Int.random(in: -2...2, using: &self)))
            default: now += Int128.random(in: 0...spacing * 2, using: &self)
            }
            let cost = Bool.random(using: &self) ? 1 : Int.random(in: 0...burst + 1, using: &self)
            return (Moment(now), cost)
        }
    }
}
