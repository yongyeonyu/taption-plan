import Foundation
import XCTest
@testable import TaptionTripShare
import TaptionTripShareTesting

/// 소켓 쓰기가 응답 전에 끊겨도(서버에서는 됐을 수 있음) 따라잡아 로컬 사본을 맞추는지 본다(DBG1212A01).
final class ShareInterruptedWriteTests: XCTestCase {
    func testInterruptedSocketWriteSchedulesCatchUp() async throws {
        let room = try await TestRoom.make()
        let clock = TestClock()
        let owner = try await room.liveSession(room.owner, clock: clock)
        await room.server.loseSocketReply(to: "write")

        let id = ShareIdentifiers.itemID()
        await assertThrows(.interrupted) {
            try await owner.write([.create(id: id, content: plan("응답을 잃은 일정"), group: nil)])
        }
        // 소켓은 열린 채라 다시 잇기·서버 확인이 없다. 보이는 것은 쓰기 실패 뒤의 따라잡기 덕이다.
        try await eventually { await owner.item(id) != nil }
        let rev = await owner.view().rev
        XCTAssertEqual(rev, 1)
    }
}
