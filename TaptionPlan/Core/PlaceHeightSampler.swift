@preconcurrency import CoreMotion
import Foundation

/// 기압을 `count`번 읽는다. 기압계가 없거나 시간이 다 되면 그때까지 읽은 값을 준다.
@MainActor
final class PlaceHeightSampler {
    private let altimeter = CMAltimeter()

    func pressures(count: Int, timeout: TimeInterval, onSample: @escaping @MainActor () -> Void) async -> [Double] {
        guard CMAltimeter.isRelativeAltitudeAvailable() else {
            // 기압계가 없어도 GPS 고도는 같은 시간 동안 읽는다.
            for _ in 0..<count where !Task.isCancelled {
                onSample()
                try? await Task.sleep(for: .seconds(1))
            }
            return []
        }
        let altimeter = self.altimeter
        let stream = AsyncStream<Double> { continuation in
            altimeter.startRelativeAltitudeUpdates(to: .main) { data, _ in
                if let pressure = data?.pressure.doubleValue { continuation.yield(pressure) }
            }
            let timer = Task {
                try? await Task.sleep(for: .seconds(timeout))
                continuation.finish()
            }
            continuation.onTermination = { _ in
                timer.cancel()
                altimeter.stopRelativeAltitudeUpdates()
            }
        }
        var values: [Double] = []
        for await pressure in stream {
            values.append(pressure)
            onSample()
            if values.count >= count { break }
        }
        return values
    }
}
