import CoreLocation
import DemoKitaKit

enum LocationError: LocalizedError {
    case denied, unavailable
    var errorDescription: String? {
        switch self {
        case .denied: tr("位置情報の利用が許可されていません。設定アプリで許可してください")
        case .unavailable: tr("位置を取得できませんでした")
        }
    }
}

/// 参加に使える位置が取れない理由。利用者が設定で直せるもの
enum LocationProblem {
    case denied, reducedAccuracy

    var title: String {
        switch self {
        case .denied: tr("位置情報がオフです")
        case .reducedAccuracy: tr("正確な位置情報がオフです")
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
    /// この精度（m）に届いたら、すぐに返す
    private var goal = 100.0
    /// 目標に届かないときに、より良い値を少しだけ待つ
    private var settling: Task<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    var problem: LocationProblem? {
        switch manager.authorizationStatus {
        case .denied, .restricted: .denied
        case .authorizedWhenInUse, .authorizedAlways: manager.accuracyAuthorization == .reducedAccuracy ? .reducedAccuracy : nil
        default: nil
        }
    }

    /// precise は、位置をそのまま地図に出すとき。精度が上がるのを少し待つ
    func current(precise: Bool = false) async throws -> LocationSample {
        let location = try await withCheckedThrowingContinuation { continuation in
            goal = precise ? 10 : (waiting.isEmpty ? 100 : goal)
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
        settling?.cancel()
        settling = nil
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
            let fresh = -location.timestamp.timeIntervalSinceNow < 10
            if latest.map({ !fresh || location.horizontalAccuracy <= $0.horizontalAccuracy }) ?? true { latest = location }
            guard fresh, location.horizontalAccuracy <= 100 else { return }
            if location.horizontalAccuracy <= goal {
                finish(.success(location))
            } else if settling == nil {
                settling = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    guard !Task.isCancelled, let self, let latest else { return }
                    finish(.success(latest))
                }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 一時的に取れないだけなら、次の更新を待つ
        if (error as? CLError)?.code == .locationUnknown { return }
        MainActor.assumeIsolated { finish(.failure(LocationError.unavailable)) }
    }
}
