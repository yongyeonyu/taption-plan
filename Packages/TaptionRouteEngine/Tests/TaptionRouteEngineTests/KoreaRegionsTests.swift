import Foundation
import Testing
@testable import TaptionRouteEngine

/// RGN1206A01: 앱에 든 행정구역 경계로 좌표의 시·구·동을 기기 안에서 찾는다. 좌표는 개인 자료가 아닌 반올림한 격자점이다.
struct KoreaRegionsTests {
    @Test func bundledBoundariesLoadAndResolveGridPoints() throws {
        let regions = try #require(KoreaRegions.shared)
        #expect(regions.version == 20_261_001)
        #expect(regions.count > 3_000)
        #expect(regions.place(latitude: 36.8, longitude: 127.15) == .init(province: "충청남도", city: "천안시", district: "동남구", town: "중앙동"))
        #expect(regions.place(latitude: 37.5, longitude: 127.0) == .init(province: "서울특별시", city: "서초구", town: "반포4동"))
        #expect(regions.place(latitude: 33.5, longitude: 126.5)?.city == "제주시")
        #expect(regions.place(latitude: 35.2, longitude: 129.0)?.province == "부산광역시")
    }

    @Test func outsideKoreaAndBadInputAreNil() throws {
        let regions = try #require(KoreaRegions.shared)
        #expect(regions.place(latitude: 35.0, longitude: 139.0) == nil)
        #expect(regions.place(latitude: 37.0, longitude: 125.0) == nil, "바다")
        #expect(regions.place(latitude: .nan, longitude: 127) == nil)
        #expect(KoreaRegions(data: Data("KRRG".utf8)) == nil, "잘린 파일은 읽지 않는다")
    }
}
