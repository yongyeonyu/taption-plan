import AVFoundation
#if DEBUG
import CallKit
#endif
import Foundation
import MediaPlayer
import TaptionPlanCore
import UIKit

// MARK: - AirPods playback and call observations

enum AirPodsActivityKind: Sendable {
    case music
    case call
}

struct AirPodsActivityObservation: Equatable, Sendable {
    var id: UUID
    var kind: AirPodsActivityKind
    var title: String
    var startedAt: Date
    var endedAt: Date?
    var routeName: String
}

/// 배포 빌드는 재생 상태만 관찰한다. 기존 통화 기록의 읽기와 분류는 유지한다.
final class AirPodsActivityService: NSObject, @unchecked Sendable {
#if DEBUG
    private let callObserver = CXCallObserver()
    private var callObservation: AirPodsActivityObservation?
    private var activeCallID: UUID?
#endif
    private var routeObservers: [NSObjectProtocol] = []
    private var handler: (@MainActor @Sendable (AirPodsActivityObservation) -> Void)?
    private var musicObservation: AirPodsActivityObservation?
    private var isStarted = false

    deinit {
        stopObservers()
    }

    func start(
        onObservation: @escaping @MainActor @Sendable (AirPodsActivityObservation) -> Void
    ) {
        handler = onObservation
        guard !isStarted else {
            refresh()
            return
        }
        isStarted = true
#if DEBUG
        callObserver.setDelegate(self, queue: .main)
#endif
        let center = NotificationCenter.default
        routeObservers = [
            center.addObserver(
                forName: AVAudioSession.routeChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refresh()
            },
            // 앱이 멈춘 동안 놓친 변화를 돌아올 때 맞춘다.
            center.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refresh()
            },
        ]
        refresh()
    }

    @discardableResult
    func stop(at date: Date = .now) -> [AirPodsActivityObservation] {
        var observations = [musicObservation]
#if DEBUG
        observations.append(callObservation)
        callObservation = nil
        activeCallID = nil
#endif
        let finished: [AirPodsActivityObservation] = observations.compactMap { observation in
            guard let observation, observation.endedAt == nil else { return nil }
            var value = observation
            value.endedAt = max(observation.startedAt, date)
            return value
        }
        musicObservation = nil
        stopObservers()
        return finished
    }

    private func refresh(at date: Date = .now) {
        guard isStarted else { return }
        let output = AVAudioSession.sharedInstance().currentRoute.outputs
            .first(where: Self.isAirPodsOutput)
        guard let output else {
            finish(&musicObservation, at: date)
#if DEBUG
            finish(&callObservation, at: date)
            activeCallID = nil
#endif
            return
        }

        let routeName = output.portName
        let nowPlaying = MPNowPlayingInfoCenter.default().nowPlayingInfo
        let playbackRate = (nowPlaying?[MPNowPlayingInfoPropertyPlaybackRate] as? NSNumber)?.doubleValue ?? 0
        // 다른 앱의 재생(시스템 음악 플레이어)은 보지 않는다. 음악 보관함 권한 문구 없이 부르면 iOS가 앱을 끈다(CRS1125A01).
        let isPlaying = playbackRate > 0
        if isPlaying {
            let title = Self.nowPlayingTitle(from: nowPlaying)
            if musicObservation?.title != title
                || musicObservation?.routeName != routeName {
                finish(&musicObservation, at: date)
                musicObservation = AirPodsActivityObservation(
                    id: UUID(),
                    kind: .music,
                    title: title,
                    startedAt: date,
                    endedAt: nil,
                    routeName: routeName
                )
                emit(musicObservation)
            }
        } else {
            finish(&musicObservation, at: date)
        }

#if DEBUG
        let activeCall = callObserver.calls.first { !$0.hasEnded }
        if let activeCall, activeCallID != activeCall.uuid {
            finish(&callObservation, at: date)
            activeCallID = activeCall.uuid
            callObservation = AirPodsActivityObservation(
                id: UUID(),
                kind: .call,
                title: "통화",
                startedAt: date,
                endedAt: nil,
                routeName: routeName
            )
            emit(callObservation)
        } else if activeCall == nil {
            finish(&callObservation, at: date)
            activeCallID = nil
        }
#endif
    }

    private func finish(
        _ observation: inout AirPodsActivityObservation?,
        at date: Date
    ) {
        guard let current = observation, current.endedAt == nil else {
            return
        }
        var value = current
        value.endedAt = max(current.startedAt, date)
        emit(value)
        observation = nil
    }

    private func emit(_ observation: AirPodsActivityObservation?) {
        guard let observation, let handler else { return }
        Task { @MainActor in
            handler(observation)
        }
    }

    private func stopObservers() {
        let center = NotificationCenter.default
        routeObservers.forEach(center.removeObserver)
        routeObservers.removeAll()
        isStarted = false
    }

    private static func isAirPodsOutput(_ output: AVAudioSessionPortDescription) -> Bool {
        let name = output.portName.localizedCaseInsensitiveContains("airpods")
        let bluetooth = output.portType == .bluetoothA2DP
            || output.portType == .bluetoothHFP
            || output.portType == .bluetoothLE
        return name && bluetooth
    }

    private static func nowPlayingTitle(
        from info: [String: Any]?
    ) -> String {
        let title = info?[MPMediaItemPropertyTitle] as? String
        let artist = info?[MPMediaItemPropertyArtist] as? String
        let values: [String] = [title, artist].compactMap { value in
            guard let value, !value.isEmpty else { return nil }
            return value
        }
        return values.isEmpty ? "음악 재생" : values.joined(separator: " · ")
    }
}

#if DEBUG
extension AirPodsActivityService: CXCallObserverDelegate {
    func callObserver(
        _ callObserver: CXCallObserver,
        callChanged call: CXCall
    ) {
        refresh()
    }
}
#endif
