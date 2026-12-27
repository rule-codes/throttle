import Rational
import Throttle

struct Moment: InstantProtocol {
    var offset: Duration

    init(_ attoseconds: Int128) { self.offset = Duration(attoseconds: attoseconds) }

    func advanced(by duration: Duration) -> Moment { Moment(offset.attoseconds + duration.attoseconds) }

    func duration(to other: Moment) -> Duration { Duration(attoseconds: other.offset.attoseconds - offset.attoseconds) }

    static func < (first: Moment, second: Moment) -> Bool { first.offset < second.offset }
}

extension Moment {
    var exact: Rational { Rational(Integer(offset.attoseconds)) }

    var before: Moment { Moment(offset.attoseconds - 1) }
}
