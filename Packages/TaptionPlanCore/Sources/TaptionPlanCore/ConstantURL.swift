import Foundation

public extension URL {
    /// 코드에 적어 둔 고정 주소(RFT1128A01). `URL(string:)!` 대신 쓴다.
    /// 주소가 틀리면 개발 중에 바로 알 수 있게 멈추고, 어떤 주소인지 메시지에 남긴다.
    init(constant string: StaticString) {
        guard let url = URL(string: "\(string)") else { preconditionFailure("잘못된 고정 주소: \(string)") }
        self = url
    }
}
