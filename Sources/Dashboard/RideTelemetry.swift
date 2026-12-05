import Foundation
import CoreLocation
import UIKit

/// Phone location is kept active in the background only for a requested ride session.
final class RideTelemetry: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var snapshot = DialSnapshot()
    @Published private(set) var status = "定位未启用"
    @Published private(set) var recording = false
    @Published private(set) var enabled = false
    private let manager = CLLocationManager()
    private var timer: Timer?
    private var lastFix: CLLocation?
    private var lastTelemetryDate: Date?
    private var distance = 0.0
    private var accumulated: TimeInterval = 0
    private var segmentStart: Date?
    private var hasRide = false
    override init() {
        super.init(); manager.delegate = self; manager.desiredAccuracy = kCLLocationAccuracyBest
        UIDevice.current.isBatteryMonitoringEnabled = true
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        refresh()
    }
    deinit { timer?.invalidate() }
    func setBackgroundLocation(_ enabled: Bool) {
        guard let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String],
              modes.contains("location") else { return }
        manager.allowsBackgroundLocationUpdates = enabled
        manager.showsBackgroundLocationIndicator = enabled
        manager.pausesLocationUpdatesAutomatically = !enabled
    }
    func enable() {
        enabled = true
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: manager.startUpdatingLocation(); status = "等待 GPS 信号"
        default: status = "请在系统设置中允许定位"
        }
    }
    func disable() {
        pauseRide(); enabled = false; manager.stopUpdatingLocation()
        snapshot.speed = nil; snapshot.heading = nil; snapshot.altitude = nil; lastFix = nil; status = "定位已暂停"
    }
    func startRide() {
        guard !recording else { return }
        enable(); hasRide = true; recording = true; segmentStart = Date(); lastFix = nil; refresh()
    }
    func pauseRide() {
        if let start = segmentStart { accumulated += max(0, Date().timeIntervalSince(start)) }
        segmentStart = nil; recording = false; lastFix = nil; refresh()
    }
    func resetRide() { pauseRide(); hasRide = false; distance = 0; accumulated = 0; refresh() }
    private func refresh() {
        snapshot.date = Date()
        let battery = UIDevice.current.batteryLevel
        snapshot.phoneBattery = battery < 0 ? nil : Int((battery * 100).rounded())
        snapshot.trip = hasRide ? distance / 1000 : nil
        snapshot.duration = hasRide ? accumulated + (segmentStart.map { max(0, Date().timeIntervalSince($0)) } ?? 0) : nil
        if let date = lastTelemetryDate, Date().timeIntervalSince(date) > 10 {
            snapshot.speed = nil; snapshot.heading = nil; snapshot.altitude = nil; lastFix = nil
            lastTelemetryDate = nil
            if enabled { status = "GPS 信号已过期" }
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard enabled else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: manager.startUpdatingLocation(); status = "等待 GPS 信号"
        case .denied, .restricted: status = "定位未获授权"; snapshot.speed = nil; snapshot.heading = nil; snapshot.altitude = nil; lastFix = nil
        default: break
        }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard enabled, let fix = locations.last, abs(fix.timestamp.timeIntervalSinceNow) <= 10,
              fix.horizontalAccuracy >= 0, fix.horizontalAccuracy <= 30 else {
            snapshot.speed = nil; snapshot.heading = nil; snapshot.altitude = nil; lastFix = nil; return
        }
        if recording, let previous = lastFix { distance += Self.validDistance(from: previous, to: fix) }
        lastFix = fix
        lastTelemetryDate = fix.timestamp
        snapshot.speed = fix.speed >= 0 ? Int((fix.speed * 3.6).rounded()) : nil
        snapshot.heading = fix.course >= 0 && fix.speed >= 1 ? fix.course : nil
        snapshot.altitude = fix.verticalAccuracy >= 0 && fix.verticalAccuracy <= 30 ? fix.altitude : nil
        status = "GPS 已更新"; refresh()
    }
    static func validDistance(from previous: CLLocation, to fix: CLLocation) -> Double {
        let dt = fix.timestamp.timeIntervalSince(previous.timestamp)
        let meters = fix.distance(from: previous)
        guard dt > 0, dt <= 10, previous.horizontalAccuracy >= 0, previous.horizontalAccuracy <= 20,
              fix.horizontalAccuracy >= 0, fix.horizontalAccuracy <= 20, fix.speed >= 1,
              meters.isFinite, meters / dt <= 55 else { return 0 }
        return meters
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        snapshot.speed = nil; snapshot.heading = nil; snapshot.altitude = nil; lastFix = nil; status = "定位暂不可用"
    }
}
