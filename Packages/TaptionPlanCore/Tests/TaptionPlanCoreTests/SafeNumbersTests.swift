import XCTest
@testable import TaptionPlanCore

/// `Int(saturating:)` 속성 시험(REL1130A04). 어떤 Double을 넣어도 멈추지 않고,
/// Int 범위 안에서는 `Int(_:)`와 같으며, 큰 값은 큰 쪽 끝값이 된다(순서 보존).
final class SafeNumbersTests: XCTestCase {
    private struct Gen {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        /// 모든 비트 무늬(NaN·무한·아주 큰 값 포함)를 고르게 낸다.
        mutating func anyDouble() -> Double { Double(bitPattern: next()) }
    }

    func testEdgeValues() {
        XCTAssertEqual(Int(saturating: .nan), 0)
        XCTAssertEqual(Int(saturating: .infinity), .max)
        XCTAssertEqual(Int(saturating: -.infinity), .min)
        XCTAssertEqual(Int(saturating: 1e20), .max)
        XCTAssertEqual(Int(saturating: -1e20), .min)
        XCTAssertEqual(Int(saturating: Double(Int.max)), .max, "2^63은 범위 밖이라 끝값")
        XCTAssertEqual(Int(saturating: Double(Int.min)), .min, "-2^63은 정확히 Int.min")
        XCTAssertEqual(Int(saturating: 9_007_199_254_740_993), 9_007_199_254_740_992)
        XCTAssertEqual(Int(saturating: -2.9), -2)
        XCTAssertEqual(Int(saturating: 12_345.6.rounded()), 12_346)
    }

    func testAnyDoubleNeverTrapsAndMatchesIntInsideRangeAndKeepsOrder() {
        var gen = Gen(state: 0x5AFE_1130)
        let limit = Double(Int.max)
        for _ in 0..<20_000 {
            let a = gen.anyDouble(), b = gen.anyDouble()
            let x = Int(saturating: a)
            if a.isNaN {
                XCTAssertEqual(x, 0)
            } else if a >= -limit, a < limit {
                XCTAssertEqual(x, Int(a), "범위 안에서는 그대로: \(a)")
            } else {
                XCTAssertEqual(x, a > 0 ? .max : .min, "범위 밖은 끝값: \(a)")
            }
            if !a.isNaN, !b.isNaN, a <= b {
                XCTAssertLessThanOrEqual(Int(saturating: a), Int(saturating: b), "순서를 지킨다: \(a) ≤ \(b)")
            }
        }
    }
}
