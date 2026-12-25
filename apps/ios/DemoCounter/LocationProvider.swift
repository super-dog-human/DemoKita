import CoreLocation
import DemoCounterKit

enum LocationError: LocalizedError {
    case denied, unavailable
    var errorDescription: String? {
        switch self {
        case .denied: "位置情報の利用が許可されていません。設定アプリで許可してください"
        case .unavailable: "位置を取得できませんでした"
        }
    }
}

/// 必要なときだけ位置を取る。バックグラウンドでは使わない
@MainActor
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<CLLocation, Error>] = []
    private var latest: CLLocation?
    private var timeout: Task<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    func current() async throws -> LocationSample {
        let location = try await withCheckedThrowingContinuation { continuation in
            waiting.append(continuation)
            switch manager.authorizationStatus {
            case .notDetermined: manager.requestWhenInUseAuthorization()
            case .denied, .restricted: finish(.failure(LocationError.denied))
            default: start()
            }
        }
        let source = location.sourceInformation
        return LocationSample(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            horizontalAccuracy: location.horizontalAccuracy,
            capturedAt: location.timestamp,
            simulated: source?.isSimulatedBySoftware ?? false,
            externalAccessory: source?.isProducedByAccessory ?? false)
    }

    /// 最初に届くのは古いキャッシュのことがあるので、新しくて精度の良いものを待つ
    private func start() {
        latest = nil
        manager.startUpdatingLocation()
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled, let self else { return }
            // 条件に届かなくても返して、判定はサーバーに任せる
            finish(latest.map { .success($0) } ?? .failure(LocationError.unavailable))
        }
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        timeout?.cancel()
        manager.stopUpdatingLocation()
        let continuations = waiting
        waiting = []
        for continuation in continuations { continuation.resume(with: result) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            guard !waiting.isEmpty else { return }
            // デリゲートの引数は actor をまたげないので、同じものを self から使う
            switch self.manager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways: start()
            case .denied, .restricted: finish(.failure(LocationError.denied))
            default: break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated {
            guard !waiting.isEmpty, let location = locations.last else { return }
            latest = location
            if -location.timestamp.timeIntervalSinceNow < 10, location.horizontalAccuracy <= 100 {
                finish(.success(location))
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 一時的に取れないだけなら、次の更新を待つ
        if (error as? CLError)?.code == .locationUnknown { return }
        MainActor.assumeIsolated { finish(.failure(LocationError.unavailable)) }
    }
}
