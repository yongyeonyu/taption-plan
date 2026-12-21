import SwiftUI
import TaptionPlanStore

/// One animation source for the iPhone preview, iPhone/Watch widgets, and the
/// Watch app.  The renderer is deliberately stateless: the caller supplies a
/// pose, so WidgetKit and WatchKit never mutate view state from a background
/// callback.
public enum TaptionCatAnimationAction: String, CaseIterable, Sendable {
    case walking
    case running
    case sitting
    case sleeping
    case grooming
    case eating
    case startled
    case ballPlay
    case fishingPlay
    case stretching
    case kneading
    case yawning

    public var movesAcrossTrack: Bool {
        self == .walking || self == .running
    }

    /// 앉은 자세를 공유하는 동작. 몸통 크기와 다리 길이를 함께 쓴다.
    public var sitsUpright: Bool {
        switch self {
        case .sitting, .grooming, .kneading, .yawning: true
        default: false
        }
    }
}

/// 걸음 위상과 별개로 도는 미세 동작.  눈 깜빡임·귀 털기·꼬리 끝 흔들림은
/// 각자 다른 주기를 쓰므로, 위젯이 드문드문 그리는 프레임끼리도 표정이
/// 달라져 고양이가 얼어붙어 보이지 않는다.
public struct TaptionCatIdleBeat: Equatable, Sendable {
    /// 1이면 눈을 완전히 뜬 상태, 0이면 감은 상태.
    public var eyeOpenness: Double
    /// -1...1. 귀를 터는 순간에만 크게 움직인다.
    public var earFlick: Double
    /// -1...1. 꼬리 끝만 살짝 젓는 양.
    public var tailTip: Double

    /// 동작 줄이기에서 쓰는 완전 정지 값.
    public static let still = TaptionCatIdleBeat(
        eyeOpenness: 1,
        earFlick: 0,
        tailTip: 0
    )

    public static func beat(
        at date: Date,
        reducesMotion: Bool = false
    ) -> TaptionCatIdleBeat {
        guard !reducesMotion else { return .still }
        let seconds = date.timeIntervalSinceReferenceDate
        // 유효하지 않은 날짜에서 나머지 연산이 NaN이 되는 것을 막는다.
        guard seconds.isFinite, abs(seconds) < 9e15 else { return .still }
        return TaptionCatIdleBeat(
            eyeOpenness: eyeOpenness(at: seconds),
            earFlick: earFlick(at: seconds),
            tailTip: sin(2 * .pi * cyclePosition(seconds, period: 2.9))
        )
    }

    private static func eyeOpenness(at seconds: Double) -> Double {
        let t = cyclePosition(seconds, period: 3.6) * 3.6
        return switch t {
        case ..<0.08: 0.45
        case ..<0.20: 0
        case ..<0.30: 0.55
        default: 1
        }
    }

    private static func earFlick(at seconds: Double) -> Double {
        let t = cyclePosition(seconds, period: 5.2) * 5.2
        let flick = t < 0.32 ? sin(2 * .pi * t / 0.32) : 0
        let sway = 0.14 * sin(2 * .pi * cyclePosition(seconds, period: 4.4))
        return min(1, max(-1, flick + sway))
    }

    private static func cyclePosition(
        _ seconds: Double,
        period: Double
    ) -> Double {
        let value = seconds.truncatingRemainder(dividingBy: period) / period
        return value < 0 ? value + 1 : value
    }

    public init(
        eyeOpenness: Double,
        earFlick: Double,
        tailTip: Double
    ) {
        self.eyeOpenness = eyeOpenness
        self.earFlick = earFlick
        self.tailTip = tailTip
    }
}

public struct TaptionCatMotionDetails: Equatable, Sendable {
    public var tailSwing: Double
    public var headTiltDegrees: Double
    /// -1...1. 다리·앞발·소품이 함께 쓰는 연속 값.
    public var legSwing: Double

    public init(
        tailSwing: Double,
        headTiltDegrees: Double,
        legSwing: Double
    ) {
        self.tailSwing = tailSwing
        self.headTiltDegrees = headTiltDegrees
        self.legSwing = legSwing
    }
}

public struct TaptionCatAnimationPose: Equatable, Sendable {
    public var progress: Double
    public var facesLeft: Bool
    public var phase: Int
    public var action: TaptionCatAnimationAction
    public var tailSwing: Double
    public var headTiltDegrees: Double
    public var legSwing: Double = 0
    public var idle: TaptionCatIdleBeat = .still

    /// 한 주기 동안 0에서 1까지 부드럽게 차올랐다 내려가는 값.
    public var cycleEase: Double {
        let count = TaptionCatAnimationEngine.phaseCount
        let index = ((phase % count) + count) % count
        return (1 - cos(2 * .pi * Double(index) / Double(count))) / 2
    }

    public init(
        progress: Double,
        facesLeft: Bool,
        phase: Int,
        action: TaptionCatAnimationAction,
        tailSwing: Double,
        headTiltDegrees: Double,
        legSwing: Double = 0,
        idle: TaptionCatIdleBeat = .still
    ) {
        self.progress = progress
        self.facesLeft = facesLeft
        self.phase = phase
        self.action = action
        self.tailSwing = tailSwing
        self.headTiltDegrees = headTiltDegrees
        self.legSwing = legSwing
        self.idle = idle
    }
}

public enum TaptionCatAnimationEngine {
    /// A small, deterministic frame clock keeps the same gait on iPhone,
    /// WidgetKit and watchOS.  TimelineView supplies the actual redraw date.
    public static let stepDuration: TimeInterval = 0.12
    /// 모든 동작은 실제 자세가 다른 6장의 스프라이트로 한 주기를 돈다.
    public static let phaseCount = 6
    private static let stepCount = 40

    public static func pose(
        at date: Date,
        preferredAction: TaptionCatAnimationAction? = nil,
        reducesMotion: Bool = false
    ) -> TaptionCatAnimationPose {
        // 유효하지 않은 날짜가 들어오면 Int64 변환 자체가 런타임 트랩이다.
        let elapsed = date.timeIntervalSinceReferenceDate / stepDuration
        guard elapsed.isFinite,
              elapsed > -9e15,
              elapsed < 9e15 else {
            return TaptionCatAnimationPose(
                progress: 0.5,
                facesLeft: false,
                phase: 0,
                action: .sitting,
                tailSwing: 0,
                headTiltDegrees: 0,
                legSwing: 0,
                idle: .still
            )
        }
        let rawStep = Int64(floor(elapsed))
        let count = Int64(stepCount)
        let step = Int(((rawStep % count) + count) % count)
        let phase = reducesMotion ? 0 : step % phaseCount
        let action = preferredAction ?? .walking
        let moves = action.movesAcrossTrack && !reducesMotion
        let outward = step <= stepCount / 2
        let distance = outward
            ? Double(step) / Double(stepCount / 2)
            : Double(stepCount - step) / Double(stepCount / 2)
        let motion = motionDetails(for: action, phase: phase)
        return TaptionCatAnimationPose(
            progress: moves ? min(1, max(0, distance)) : 0.5,
            facesLeft: moves && !outward,
            phase: phase,
            action: reducesMotion ? .sitting : action,
            tailSwing: reducesMotion ? 0 : motion.tailSwing,
            headTiltDegrees: reducesMotion ? 0 : motion.headTiltDegrees,
            legSwing: reducesMotion ? 0 : motion.legSwing,
            idle: TaptionCatIdleBeat.beat(at: date, reducesMotion: reducesMotion)
        )
    }

    public static func pose(
        from action: String,
        progress: Double,
        phase: Int,
        facesLeft: Bool,
        tailSwing: Double,
        headTiltDegrees: Double,
        legSwing: Double = 0,
        idle: TaptionCatIdleBeat = .still
    ) -> TaptionCatAnimationPose {
        TaptionCatAnimationPose(
            progress: min(1, max(0, progress)),
            facesLeft: facesLeft,
            phase: phase,
            action: TaptionCatAnimationAction(rawValue: action) ?? .walking,
            tailSwing: tailSwing,
            headTiltDegrees: headTiltDegrees,
            legSwing: legSwing,
            idle: idle
        )
    }

    public static func motionDetails(
        for action: TaptionCatAnimationAction,
        phase: Int
    ) -> TaptionCatMotionDetails {
        let index = ((phase % phaseCount) + phaseCount) % phaseCount
        let angle = 2 * Double.pi * Double(index) / Double(phaseCount)
        let tail = sin(angle)
        let head = -4 * cos(angle)
        let step = sin(angle)
        let quickStep = sin(2 * angle)
        let ease = (1 - cos(angle)) / 2

        return switch action {
        case .walking:
            .init(tailSwing: tail, headTiltDegrees: head, legSwing: step)
        case .running:
            .init(
                tailSwing: -tail,
                headTiltDegrees: head * 1.45,
                legSwing: quickStep
            )
        case .sitting:
            .init(
                tailSwing: tail * 0.55,
                headTiltDegrees: head * 1.25,
                legSwing: step * 0.2
            )
        case .grooming:
            .init(
                tailSwing: tail * 0.38,
                headTiltDegrees: -2.5 - 8.5 * cos(angle),
                legSwing: step
            )
        case .startled:
            .init(tailSwing: 1, headTiltDegrees: -7, legSwing: 0)
        case .sleeping:
            .init(
                tailSwing: tail * 0.16,
                headTiltDegrees: 7,
                legSwing: step * 0.35
            )
        case .eating:
            .init(
                tailSwing: tail * 0.28,
                headTiltDegrees: 12,
                legSwing: quickStep * 0.7
            )
        case .ballPlay:
            .init(
                tailSwing: -tail * 0.85,
                headTiltDegrees: head * 1.6,
                legSwing: quickStep
            )
        case .fishingPlay:
            .init(
                tailSwing: tail * 0.72,
                headTiltDegrees: 4.5 * sin(angle) + 4.5 * sin(2 * angle),
                legSwing: step
            )
        case .stretching:
            .init(
                tailSwing: 0.4 + 0.4 * tail,
                headTiltDegrees: 3 + 4 * ease,
                legSwing: step * 0.4
            )
        case .kneading:
            .init(
                tailSwing: tail * 0.3,
                headTiltDegrees: 4 + 2 * cos(angle),
                legSwing: quickStep
            )
        case .yawning:
            .init(
                tailSwing: tail * 0.35,
                headTiltDegrees: -3 - 9 * ease,
                legSwing: step * 0.2
            )
        }
    }
}

public struct TaptionCatAnimationView: View {
    public let style: String
    public let pose: TaptionCatAnimationPose
    public let reducesMotion: Bool
    public var scene: TaptionHwarangPose? = nil

    public var body: some View {
        GeometryReader { proxy in
            // 컴플리케이션 초기 레이아웃에서 크기가 0이나 NaN으로 들어올 수
            // 있다. 그대로 쓰면 프레임과 오프셋이 NaN이 된다.
            let width = proxy.size.width.isFinite
                ? max(0, proxy.size.width)
                : 52
            let catWidth = min(52, width)
            let available = max(0, width - catWidth)
            let progress = pose.progress.isFinite
                ? min(1, max(0, pose.progress))
                : 0.5
            let swing = pose.legSwing.isFinite
                ? min(1, max(-1, pose.legSwing))
                : 0
            let bounce: CGFloat = reducesMotion
                ? 0
                : (pose.action == .running
                    ? CGFloat(1 - 4 * abs(swing))
                    : pose.action.movesAcrossTrack
                        ? CGFloat(-1.5 * abs(swing))
                        : 0)
            TaptionCatFigure(
                style: style,
                pose: pose,
                reducesMotion: reducesMotion,
                scene: scene
            )
            .frame(width: catWidth, height: 32)
            .scaleEffect(x: pose.facesLeft ? -1 : 1, y: 1)
            .offset(x: available * progress, y: bounce)
        }
        .accessibilityLabel(MapHomeLanguage.current.text("고양이 애니메이션", "Cat animation"))
    }

    public init(
        style: String,
        pose: TaptionCatAnimationPose,
        reducesMotion: Bool,
        scene: TaptionHwarangPose? = nil
    ) {
        self.style = style
        self.pose = pose
        self.reducesMotion = reducesMotion
        self.scene = scene
    }
}

private struct TaptionCatFigure: View {
    public let style: String
    public let pose: TaptionCatAnimationPose
    public let reducesMotion: Bool
    public let scene: TaptionHwarangPose?

    public var body: some View {
        if let scene {
            TaptionCatPoseSprite(
                style: style,
                pose: scene,
                frame: reducesMotion ? 0 : pose.phase
            )
            .frame(width: 52, height: 32)
        } else {
            TaptionCatAtlasIllustration(
                style: style,
                pose: pose,
                reducesMotion: reducesMotion
            )
        }
    }
}

private struct TaptionCatAtlasIllustration: View {
    public let style: String
    public let pose: TaptionCatAnimationPose
    public let reducesMotion: Bool

    private var action: TaptionCatAnimationAction { pose.action }

    public var body: some View {
        TaptionCatAtlasSprite(
            style: style,
            action: action,
            frame: reducesMotion ? 0 : pose.phase
        )
            .frame(width: 52, height: 32)
    }
}

/// 아틀라스 사본은 위젯(잠금화면·다이나믹 아일랜드가 쓴다)과 워치에만 둔다. 앱은 자기 안에 든 위젯의 것을 읽는다(OPT1102A01).
public enum TaptionCatAtlasBundle {
    public static let current: Bundle = Bundle.main.builtInPlugInsURL
        .map { $0.appendingPathComponent("TaptionPlanWidget.appex") }
        .flatMap(Bundle.init(url:)) ?? .main
}

/// 지도 배지에서 프레임을 직접 골라 쓰기 위해 모듈 내부로 공개한다.
public struct TaptionCatAtlasSprite: View {
    public let style: String
    public let action: TaptionCatAnimationAction
    public let frame: Int

    public var actionIndex: Int {
        switch action {
        case .walking: 0
        case .running: 1
        case .sitting: 2
        case .sleeping: 3
        case .grooming: 4
        case .eating: 5
        case .startled: 6
        case .ballPlay: 7
        case .fishingPlay: 8
        case .stretching: 9
        case .kneading: 10
        case .yawning: 11
        }
    }

    public var assetName: String {
        switch style.lowercased() {
        case "white", "흰색 고양이": "TaptionCatAtlasWhite"
        case "mackerel", "고등어 고양이": "TaptionCatAtlasMackerel"
        case "black", "검정 고양이": "TaptionCatAtlasBlack"
        case "gray", "회색 고양이": "TaptionCatAtlasGray"
        case "cheese", "치즈 고양이": "TaptionCatAtlasCheese"
        case "cow", "젖소무늬 고양이": "TaptionCatAtlasCow"
        default: "TaptionCatAtlasCalico"
        }
    }

    public var body: some View {
        let frameIndex = ((frame % 6) + 6) % 6
        Image(assetName, bundle: TaptionCatAtlasBundle.current)
            .resizable()
            .interpolation(.high)
            .frame(width: 312, height: 384)
            .offset(
                x: -CGFloat(frameIndex) * 52,
                y: -CGFloat(actionIndex) * 32
            )
            .frame(width: 52, height: 32, alignment: .topLeading)
            .clipped()
            .id("\(assetName)-\(actionIndex)-\(frameIndex)")
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
    }

    public init(
        style: String,
        action: TaptionCatAnimationAction,
        frame: Int
    ) {
        self.style = style
        self.action = action
        self.frame = frame
    }
}

/// 홈 화면 위젯의 상세활동 장면. 위젯은 큰 비트맵 대신 잘라 보여 주는 트리를 쓴다(`TaptionCatAtlasSprite`와 같다).
public struct TaptionCatPoseSprite: View {
    public let style: String
    public let pose: TaptionHwarangPose
    public let frame: Int

    public var body: some View {
        let count = TaptionHwarangPose.frameCount
        let column = ((frame % count) + count) % count
        Image(TaptionHwarangPose.assetName(style: style), bundle: TaptionCatAtlasBundle.current)
            .resizable()
            .interpolation(.high)
            .frame(
                width: 52 * CGFloat(count),
                height: 32 * CGFloat(TaptionHwarangPose.allCases.count)
            )
            .offset(
                x: -CGFloat(column) * 52,
                y: -CGFloat(pose.row) * 32
            )
            .frame(width: 52, height: 32, alignment: .topLeading)
            // 칸 끝까지 찬 그림이 확대 보간으로 옆 줄에 번지지 않게 위아래를 조금 덜어 낸다.
            .clipped()
            .mask(Rectangle().padding(.vertical, 0.5))
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
    }

    public init(
        style: String,
        pose: TaptionHwarangPose,
        frame: Int
    ) {
        self.style = style
        self.pose = pose
        self.frame = frame
    }
}

extension TaptionHwarangPose {
    private static let atlasStyles: Set<String> = ["white", "calico", "mackerel"]

    /// 위젯 고양이가 지금 그릴 장면. 트랙을 오가거나 놀라는 순간과 장면 그림이 없는 털색은 기존 동작 그림을 쓴다.
    public static func widgetScene(
        style: String,
        categoryID: String,
        title: String,
        action: TaptionWidgetCatAction,
        reducesMotion: Bool
    ) -> Self? {
        guard atlasStyles.contains(style),
              reducesMotion || !(action.movesAcrossTrack || action == .startled)
        else { return nil }
        return resolve(categoryID: categoryID, title: title)
    }
}

#if canImport(UIKit)
import UIKit
import TaptionPlanCore
import TaptionPlanStore
import TaptionDiagnostics
import TaptionWatchSync

/// Live Activity receives a flattened, bounded bitmap rather than a clipped atlas tree.
@MainActor
public enum TaptionCatAtlasBitmap {
    private static let cache: NSCache<NSString, UIImage> = {
        let result = NSCache<NSString, UIImage>()
        result.countLimit = 72
        result.totalCostLimit = 1_024 * 1_024
        return result
    }()

    public static func image(style: String, action: TaptionCatAnimationAction, frame: Int) -> UIImage? {
        let sprite = TaptionCatAtlasSprite(style: style, action: action, frame: frame)
        let normalizedFrame = ((frame % 6) + 6) % 6
        let key = "\(sprite.assetName)-\(sprite.actionIndex)-\(normalizedFrame)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let atlas = UIImage(named: sprite.assetName, in: TaptionCatAtlasBundle.current, with: nil)?.cgImage else { return nil }
        let width = atlas.width / 6
        let height = atlas.height / 12
        guard width > 0, height > 0,
              let cropped = atlas.cropping(to: CGRect(x: normalizedFrame * width,
                  y: sprite.actionIndex * height, width: width, height: height)) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        format.preferredRange = .standard
        let result = UIGraphicsImageRenderer(size: CGSize(width: 52, height: 32), format: format).image { _ in
            UIImage(cgImage: cropped).draw(in: CGRect(x: 0, y: 0, width: 52, height: 32))
        }
        cache.setObject(result, forKey: key, cost: 104 * 64 * 4)
        return result
    }
}
#endif
