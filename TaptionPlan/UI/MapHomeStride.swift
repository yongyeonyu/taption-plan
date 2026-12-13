import CoreMotion
import MapKit
import Photos
import SwiftUI
import UserNotifications

enum MapHomeStride {
    static let storageKey = "mapHomeStrideMeters"
    static let defaultMeters = 20.0 / 26.5
    static let allowedRange = 0.3...1.5

    static var current: Double { stored() }

    /// 저장된 보폭(범위 밖이면 기본값). 시험은 따로 만든 저장소를 넘긴다(TDB1213A07).
    static func stored(in defaults: UserDefaults = .standard) -> Double {
        let stored = defaults.double(forKey: storageKey)
        return allowedRange.contains(stored) ? stored : defaultMeters
    }

    /// 걸어간 거리(m)와 그때의 걸음 수로 보폭을 구한다. 값이 비정상이면 nil.
    static func calibrated(distanceMeters: Double, steps: Int) -> Double? {
        guard steps >= 5, distanceMeters > 0 else { return nil }
        let stride = distanceMeters / Double(steps)
        return allowedRange.contains(stride) ? stride : nil
    }
}

/// 보폭 보정: 시작 → 정해진 거리를 걷기 → 종료 → 거리 입력으로 보폭을 저장한다. 직접 입력도 된다.
struct MapHomeStrideCalibrationSheet: View {
    let language: MapHomeLanguage
    @AppStorage(MapHomeStride.storageKey) private var strideMeters = MapHomeStride.defaultMeters
    @State private var pedometer = CMPedometer()
    @State private var isMeasuring = false
    @State private var steps = 0
    @State private var distanceText = "10"
    @State private var manualCentimeters = ""
    @State private var message: String?

    private var currentStride: Double {
        MapHomeStride.allowedRange.contains(strideMeters) ? strideMeters : MapHomeStride.defaultMeters
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(language.text("보폭 보정", "Stride calibration"))
                    .font(.tp(22, TaptionWeight.heading))
                Text(language.text(
                    "현재 보폭 \(String(format: "%.0f", currentStride * 100))cm · 걸음 수 × 보폭으로 걸음 환산 거리를 계산합니다.",
                    "Stride \(String(format: "%.0f", currentStride * 100)) cm · used for step-based distance."
                ))
                .font(.tp(13, .medium))
                .foregroundStyle(Color.tpSecondary)

                VStack(alignment: .leading, spacing: 10) {
                    Text(language.text("1. 시작을 누르고 정한 거리를 걸은 뒤 종료를 누르세요.", "1. Tap Start, walk a known distance, then tap Stop."))
                        .font(.tp(13, .semibold))
                    Text(language.text("\(steps)걸음", "\(steps) steps"))
                        .font(.tp(34, TaptionWeight.heading))
                        .monospacedDigit()
                    Button(isMeasuring ? language.text("종료", "Stop") : language.text("시작", "Start")) {
                        isMeasuring ? stop() : start()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isMeasuring ? Color.tpHoliday : Color.tpAccent)
                    HStack {
                        Text(language.text("2. 걸은 거리", "2. Distance walked"))
                            .font(.tp(13, .semibold))
                        TextField("10", text: $distanceText)
                            .keyboardType(.decimalPad)
                            .tpInputField()
                            .frame(width: 80)
                        Text("m")
                        Spacer()
                        Button(language.text("보폭 저장", "Save")) { saveMeasured() }
                            .buttonStyle(.bordered)
                            .disabled(isMeasuring || steps < 5)
                    }
                }
                .padding(14)
                .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))

                HStack {
                    Text(language.text("직접 입력", "Manual"))
                        .font(.tp(13, .semibold))
                    TextField("75", text: $manualCentimeters)
                        .keyboardType(.decimalPad)
                        .tpInputField()
                        .frame(width: 80)
                    Text("cm")
                    Spacer()
                    Button(language.text("저장", "Save")) { saveManual() }.buttonStyle(.bordered)
                }
                if let message {
                    Text(message).font(.tp(13, .medium)).foregroundStyle(Color.tpAccent)
                }
            }
            .padding(22)
        }
        .background(Color.tpBackground)
        .onDisappear { pedometer.stopUpdates() }
    }

    private func start() {
        guard CMPedometer.isStepCountingAvailable() else {
            message = language.text("이 기기에서는 걸음 수를 쓸 수 없습니다.", "Step counting is unavailable on this device.")
            return
        }
        steps = 0
        message = nil
        isMeasuring = true
        pedometer.startUpdates(from: Date()) { data, error in
            Task { @MainActor in
                if let data {
                    steps = data.numberOfSteps.intValue
                } else if error != nil {
                    // 동작·피트니스 권한이 없거나 측정이 막혔을 때 멈추고 이유를 보여 준다.
                    pedometer.stopUpdates()
                    isMeasuring = false
                    message = language.text(
                        "걸음 측정을 할 수 없어요. 설정에서 동작 및 피트니스 권한을 허용해 주세요.",
                        "Steps unavailable. Allow Motion & Fitness in Settings."
                    )
                }
            }
        }
    }

    private func stop() {
        pedometer.stopUpdates()
        isMeasuring = false
    }

    private func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }

    private func saveMeasured() {
        guard let distance = number(distanceText),
              let stride = MapHomeStride.calibrated(distanceMeters: distance, steps: steps) else {
            message = language.text("거리나 걸음 수가 맞지 않습니다(보폭 30~150cm).", "Distance or steps look wrong (stride 30–150 cm).")
            return
        }
        strideMeters = stride
        message = language.text("보폭 \(String(format: "%.0f", stride * 100))cm로 저장했습니다.", "Saved \(String(format: "%.0f", stride * 100)) cm.")
    }

    private func saveManual() {
        guard let centimeters = number(manualCentimeters), MapHomeStride.allowedRange.contains(centimeters / 100) else {
            message = language.text("30~150cm 사이로 입력해 주세요.", "Enter 30–150 cm.")
            return
        }
        strideMeters = centimeters / 100
        message = language.text("보폭 \(String(format: "%.0f", centimeters))cm로 저장했습니다.", "Saved \(String(format: "%.0f", centimeters)) cm.")
    }
}

/// 땅 타일(집 주변 땅 따먹기). 화면이 지저분해 보여 대표 결정으로 숨긴다. 보상 데이터는 그대로 둔다.
enum MapHomeLandFeature {
    static let isVisible = false
}
