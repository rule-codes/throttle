import Rational
import Throttle

struct Bucket {
    let rate: Rational
    let burst: Rational
    var debt = Rational.zero
    var last = Rational.zero

    init(_ limit: Throttle) throws(Rational.Error) {
        self.rate = try Rational(numerator: Integer(Int(clamping: limit.count)), denominator: Integer(limit.period.attoseconds))
        self.burst = Rational(Int(clamping: limit.burst))
    }
}

extension Bucket {
    func owed(at instant: Moment) -> Rational {
        let paid = rate * (instant.exact - last)
        return debt > paid ? debt - paid : .zero
    }

    func admits(_ cost: Int, at instant: Moment) -> Bool { owed(at: instant) + Rational(cost) <= burst }

    func remaining(at instant: Moment) -> Integer { (burst - owed(at: instant)).floor }

    mutating func consume(_ cost: Int, at instant: Moment) {
        debt = owed(at: instant) + Rational(cost)
        last = instant.exact
    }
}
