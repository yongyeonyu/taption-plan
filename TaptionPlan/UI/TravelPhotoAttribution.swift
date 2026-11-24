import Foundation

/// 다른 사이트에서 받아 온 장소 사진의 출처 표시(WPA1124A02, App Store 5.2.2 대비).
/// 서버는 출처를 「작가 · Unsplash」「Mapillary · 작가」「블로그 이름」처럼 한 줄로 붙여 보낸다.
/// 작가가 있으면 「Photo by 작가 on Unsplash」(Unsplash·Pexels 규칙), 없으면 「출처: 사이트」로 적는다.
/// 위키백과·위키 공용은 원래의 「작가 · 라이선스 · Wikimedia Commons」를 그대로 둔다. 지도 그림·주변 보기·내 사진에는 표시가 없다.
enum TravelPhotoAttribution {
    /// 작가 이름을 함께 붙여 보내는 출처.
    static let providers: Set<String> = ["Unsplash", "Pexels", "Google", "Mapillary"]

    /// 출처 한 줄을 사이트와 작가로 나눈다. 알려진 출처가 아니면 전부 사이트 이름이다.
    static func parts(_ credit: String) -> (site: String, photographer: String?) {
        let trimmed = credit.trimmingCharacters(in: .whitespacesAndNewlines)
        let pieces = trimmed.components(separatedBy: " · ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard pieces.count == 2, let index = pieces.firstIndex(where: providers.contains) else { return (trimmed, nil) }
        return (pieces[index], pieces[1 - index])
    }

    /// 화면에 적을 출처. 적을 것이 없으면 nil.
    static func text(credit: String, source: TravelPlacePhoto.Source, language: MapHomeLanguage) -> String? {
        let trimmed = credit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        switch source {
        case .map, .street: return nil
        case .wiki, .commons: return trimmed
        case .web:
            let (site, photographer) = parts(trimmed)
            if let photographer { return language.text("사진: \(photographer) · \(site)", "Photo by \(photographer) on \(site)") }
            return language.text("출처: \(site)", "Source: \(site)")
        }
    }
}
