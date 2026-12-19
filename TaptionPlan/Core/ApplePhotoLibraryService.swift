import Foundation
import Photos
import TaptionPlanCore

// MARK: - Photos

enum PhotoServiceError: Error {
    case imageUnavailable
    case requestCancelled
}

/// 사진 앱 조회(`PHAsset.fetchAssets`)는 사진 서비스 응답을 동기로 기다린다.
/// Swift 비동기 스레드(코어 수만큼만 있다)에서 여러 개를 한꺼번에 부르면 사진 서비스가 느릴 때 모두 막혀,
/// 같은 스레드를 쓰는 벡터 지도 타일 읽기까지 멈추고 재생이 멈춘 것처럼 보였다(PHO1123A01).
/// 그래서 조회는 이 한 줄 대기열에서 하나씩 한다.
enum PhotoLibraryQueue {
    private static let queue = DispatchQueue(label: "com.taption.plan.photo-library", qos: .userInitiated)

    static func run<Value>(_ work: @escaping @Sendable () -> sending Value) async -> sending Value {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    static func asset(_ localIdentifier: String) async -> PHAsset? {
        await run { PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject }
    }
}

final class ApplePhotoLibraryService: @unchecked Sendable {
    private let imageManager: PHImageManager

    init(imageManager: PHImageManager = .default()) {
        self.imageManager = imageManager
    }

    func permissionState() -> PermissionState {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .notDetermined:
            return .notDetermined
        case .denied, .restricted:
            return .denied
        case .limited:
            return .limited
        case .authorized:
            return .authorized
        @unknown default:
            return .unavailable
        }
    }

    func requestAccess() async -> PermissionState {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        switch status {
        case .notDetermined:
            return .notDetermined
        case .denied, .restricted:
            return .denied
        case .limited:
            return .limited
        case .authorized:
            return .authorized
        @unknown default:
            return .unavailable
        }
    }

    /// 기간 안 사진 수. 격리되지 않은 async라 메인 스레드 밖에서 읽는다(하루 카드 고르기 값).
    func momentCount(in span: TimeSpan) async -> Int {
        await PhotoLibraryQueue.run { [self] in moments(in: span).count }
    }

    /// 기간 안에 찍은 첫 사진의 번호(화면 캡처 제외). 격리되지 않은 async라 메인 스레드 밖에서 읽는다(여행 코스 보기의 그림).
    func firstPhotoID(in span: TimeSpan) async -> String? {
        await PhotoLibraryQueue.run { [self] in moments(in: span).first { $0.isScreenshot != true }?.id }
    }

    /// 기간 안 사진을 `PhotoLibraryQueue`에서 읽는다. 메인 스레드·Swift 비동기 스레드를 막지 않는다(PHO1123A01, REV1124 M5).
    func loadMoments(in span: TimeSpan, includingVideos: Bool = false) async -> [PhotoMoment] {
        await PhotoLibraryQueue.run { [self] in moments(in: span, includingVideos: includingVideos) }
    }

    /// 동기 조회. `PhotoLibraryQueue.run` 안에서 부른다(밖에서는 `loadMoments`).
    /// `includingVideos`는 지도·하단 링처럼 영상도 함께 보여 주는 화면만 켠다(사진 수 집계는 그대로).
    func moments(in span: TimeSpan, includingVideos: Bool = false) -> [PhotoMoment] {
        media(in: span, includingVideos: includingVideos).moments
    }

    func shortMedia(in span: TimeSpan) async -> (moments: [PhotoMoment], videos: Set<String>) {
        await PhotoLibraryQueue.run { [self] in media(in: span, includingVideos: true) }
    }

    func canUseShortMedia(_ ids: Set<String>, in span: TimeSpan) async -> Bool {
        guard !ids.isEmpty, permissionState().isGranted else { return false }
        return await PhotoLibraryQueue.run {
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: Array(ids), options: nil)
            guard assets.count == ids.count else { return false }
            for index in 0..<assets.count {
                let asset = assets.object(at: index)
                guard !asset.isHidden, !asset.mediaSubtypes.contains(.photoScreenshot),
                      asset.mediaType == .image || asset.mediaType == .video,
                      let date = asset.creationDate, date >= span.start, date < span.end else { return false }
            }
            return true
        }
    }

    private func media(in span: TimeSpan, includingVideos: Bool) -> (moments: [PhotoMoment], videos: Set<String>) {
        guard permissionState().isGranted else { return ([], []) }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(
            format: "creationDate >= %@ AND creationDate <= %@ AND (mediaType == %d OR mediaType == %d)",
            span.start as NSDate,
            span.end as NSDate,
            PHAssetMediaType.image.rawValue,
            (includingVideos ? PHAssetMediaType.video : .image).rawValue
        )
        options.sortDescriptors = [
            NSSortDescriptor(key: "creationDate", ascending: true)
        ]
        let result = PHAsset.fetchAssets(with: options)
        var moments: [PhotoMoment] = []
        var videos = Set<String>()
        result.enumerateObjects { asset, _, _ in
            guard let date = asset.creationDate else { return }
            if asset.mediaType == .video { videos.insert(asset.localIdentifier) }
            let point = asset.location.map {
                GeoPoint(
                    latitude: $0.coordinate.latitude,
                    longitude: $0.coordinate.longitude,
                    altitude: $0.altitude,
                    horizontalAccuracy: $0.horizontalAccuracy,
                    verticalAccuracy: $0.verticalAccuracy
                )
            }
            moments.append(
                PhotoMoment(
                    id: asset.localIdentifier,
                    capturedAt: date,
                    pixelWidth: asset.pixelWidth,
                    pixelHeight: asset.pixelHeight,
                    isFavorite: asset.isFavorite,
                    isHiddenFromTimeline: asset.isHidden,
                    location: point,
                    linkedPlanID: nil,
                    linkedPlaceID: nil,
                    isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot) ? true : nil
                )
            )
        }
        return (moments, videos)
    }

    func thumbnailJPEG(
        localIdentifier: String,
        size: CGSize,
        quality: CGFloat = 0.8
    ) async throws -> Data {
        guard let asset = await PhotoLibraryQueue.asset(localIdentifier) else {
            throw PhotoServiceError.imageUnavailable
        }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true

        return try await withCheckedThrowingContinuation { continuation in
            imageManager.requestImage(
                for: asset,
                targetSize: size,
                contentMode: .aspectFill,
                options: options
            ) { image, info in
                if (info?[PHImageCancelledKey] as? Bool) == true {
                    continuation.resume(throwing: PhotoServiceError.requestCancelled)
                    return
                }
                if let error = info?[PHImageErrorKey] as? Error {
                    continuation.resume(throwing: error)
                    return
                }
                if (info?[PHImageResultIsDegradedKey] as? Bool) == true {
                    return
                }
                guard let data = image?.jpegData(compressionQuality: quality) else {
                    continuation.resume(throwing: PhotoServiceError.imageUnavailable)
                    return
                }
                continuation.resume(returning: data)
            }
        }
    }
}
