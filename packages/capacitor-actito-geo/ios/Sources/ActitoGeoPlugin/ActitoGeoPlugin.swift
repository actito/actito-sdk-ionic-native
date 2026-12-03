import ActitoGeoKit
import ActitoKit
import Capacitor
import CoreLocation
import Foundation

private let REQUESTED_LOCATION_ALWAYS_KEY = "com.actito.geo.capacitor.requested_location_always"

@objc(ActitoGeoPlugin)
public class ActitoGeoPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "ActitoGeoPlugin"
    public let jsName = "ActitoGeoPlugin"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "hasLocationServicesEnabled", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "hasBluetoothEnabled", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getMonitoredRegions", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getEnteredRegions", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "enableLocationUpdates", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "disableLocationUpdates", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "checkPermissionStatus", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "shouldShowPermissionRationale", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "presentPermissionRationale", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "requestPermission", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openAppSettings", returnType: CAPPluginReturnPromise),
    ]

    private let locationManager = CLLocationManager()
    private var requestedPermission: PermissionGroup?
    private var requestedPermissionCall: CAPPluginCall?

    private var authorizationStatus: CLAuthorizationStatus {
        locationManager.authorizationStatus
    }

    @MainActor
    public override func load() {
        // With the UIScene lifecycle this plugin loads after launch, when Actito has already configured itself.
        // Otherwise wait for launch to finish, which is when Actito configures itself.
        if Actito.shared.isConfigured {
            updateLoggerConfiguration()
        } else {
            addApplicationLaunchListener()
        }

        EventBroker.instance.setup { self.notifyListeners($0, data: $1) }
        Actito.shared.geo().delegate = self

        locationManager.delegate = self
    }

    @objc func hasLocationServicesEnabled(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            call.resolve([
                "result": Actito.shared.geo().hasLocationServicesEnabled
            ])
        }
    }

    @objc func hasBluetoothEnabled(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            call.resolve([
                "result": Actito.shared.geo().hasBluetoothEnabled
            ])
        }
    }

    @objc func getMonitoredRegions(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            do {
                call.resolve([
                    "result": try Actito.shared.geo().monitoredRegions.map { try $0.toJson() }
                ])
            } catch {
                call.reject(error.localizedDescription)
            }
        }
    }

    @objc func getEnteredRegions(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            do {
                call.resolve([
                    "result": try Actito.shared.geo().enteredRegions.map { try $0.toJson() }
                ])
            } catch {
                call.reject(error.localizedDescription)
            }
        }
    }

    @objc func enableLocationUpdates(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            Actito.shared.geo().enableLocationUpdates()
            call.resolve()
        }
    }

    @objc func disableLocationUpdates(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            Actito.shared.geo().disableLocationUpdates()
            call.resolve()
        }
    }

    @objc func checkPermissionStatus(_ call: CAPPluginCall) {
        guard let permissionStr = call.getString("permission"), let permission = PermissionGroup(rawValue: permissionStr) else {
            call.reject("Missing 'permission' parameter.")
            return
        }

        let status = checkPermissionStatus(permission)
        call.resolve(["result": status.rawValue])
    }

    @objc func shouldShowPermissionRationale(_ call: CAPPluginCall) {
        call.resolve(["result": false])
    }

    @objc func presentPermissionRationale(_ call: CAPPluginCall) {
        call.reject("This method is not implemented in iOS.")
    }

    @objc func requestPermission(_ call: CAPPluginCall) {
        guard let permissionStr = call.getString("permission"), let permission = PermissionGroup(rawValue: permissionStr) else {
            call.reject("Missing 'permission' parameter.")
            return
        }

        let status = checkPermissionStatus(permission)

        if status == .granted || status == .permanentlyDenied || status == .restricted {
            call.resolve(["result": status.rawValue])
            return
        }

        if permission == .locationWhenInUse {
            if (Bundle.main.infoDictionary?["NSLocationWhenInUseUsageDescription"]) == nil {
                call.reject("Missing 'NSLocationWhenInUseUsageDescription' in the app bundle's Info.plist file.")
                return
            }
        }

        if permission == .locationAlways {
            if (Bundle.main.infoDictionary?["NSLocationAlwaysAndWhenInUseUsageDescription"]) == nil {
                call.reject("Missing 'NSLocationAlwaysAndWhenInUseUsageDescription' in the app bundle's Info.plist file.")
                return
            }

            if authorizationStatus == .notDetermined {
                call.reject("Location 'When in Use' should be requested before 'Location Always' request.")
                return
            }
        }

        requestedPermission = permission
        requestedPermissionCall = call

        if permission == .locationWhenInUse {
            locationManager.requestWhenInUseAuthorization()
        } else if permission == .locationAlways {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(applicationDidBecomeActive),
                name: UIApplication.didBecomeActiveNotification,
                object: nil
            )

            locationManager.requestAlwaysAuthorization()
            UserDefaults.standard.set(true, forKey: REQUESTED_LOCATION_ALWAYS_KEY)
        }
    }

    @objc func openAppSettings(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            guard let url = URL(string: UIApplication.openSettingsURLString), UIApplication.shared.canOpenURL(url) else {
                call.reject("Unable to open the application settings.")
                return
            }

            UIApplication.shared.open(url) { success in
                if success {
                    call.resolve()
                } else {
                    call.reject("Unable to open the application settings.")
                }
            }
        }
    }

    @objc private func applicationDidBecomeActive() {
        NotificationCenter.default.removeObserver(
            self,
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )

        guard let requestedPermissionCall = requestedPermissionCall else {
            return
        }

        if authorizationStatus != .authorizedAlways {
            requestedPermissionCall.resolve(["result": PermissionStatus.denied.rawValue])

            self.requestedPermission = nil
            self.requestedPermissionCall = nil
        }
    }

    private func checkPermissionStatus(_ permission: PermissionGroup) -> PermissionStatus {
        guard permission != .bluetoothScan else {
            return .granted
        }

        return determinePermissionStatus(permission, authorizationStatus: authorizationStatus)
    }

    private func determinePermissionStatus(_ permission: PermissionGroup, authorizationStatus: CLAuthorizationStatus) -> PermissionStatus {
        if permission == .locationAlways {
            switch authorizationStatus {
            case .notDetermined:
                return .denied
            case .restricted:
                return .restricted
            case .denied:
                return .permanentlyDenied
            case .authorizedWhenInUse:
                return UserDefaults.standard.bool(forKey: REQUESTED_LOCATION_ALWAYS_KEY) ? .permanentlyDenied : .denied
            case .authorizedAlways:
                return .granted
            @unknown default:
                return .denied
            }
        }

        switch authorizationStatus {
        case .notDetermined:
            return .denied
        case .restricted:
            return .restricted
        case .denied:
            return .permanentlyDenied
        case .authorizedWhenInUse, .authorizedAlways:
            return .granted
        @unknown default:
            return .denied
        }
    }
}

extension ActitoGeoPlugin: ActitoGeoDelegate {
    public func actito(_ actitoGeo: ActitoGeo, didUpdateLocations locations: [ActitoLocation]) {
        guard let location = locations.first else { return }

        do {
            EventBroker.instance.dispatchEvent("location_updated", data: try location.toJson())
        } catch {
            logger.error("Failed to emit the location_updated event.", error: error)
        }
    }

    public func actito(_ actitoGeo: ActitoGeo, didEnter region: ActitoRegion) {
        do {
            EventBroker.instance.dispatchEvent("region_entered", data: try region.toJson())
        } catch {
            logger.error("Failed to emit the region_entered event.", error: error)
        }
    }

    public func actito(_ actitoGeo: ActitoGeo, didExit region: ActitoRegion) {
        do {
            EventBroker.instance.dispatchEvent("region_exited", data: try region.toJson())
        } catch {
            logger.error("Failed to emit the region_exited event.", error: error)
        }
    }

    public func actito(_ actitoGeo: ActitoGeo, didEnter beacon: ActitoBeacon) {
        do {
            EventBroker.instance.dispatchEvent("beacon_entered", data: try beacon.toJson())
        } catch {
            logger.error("Failed to emit the beacon_entered event.", error: error)
        }
    }

    public func actito(_ actitoGeo: ActitoGeo, didExit beacon: ActitoBeacon) {
        do {
            EventBroker.instance.dispatchEvent("beacon_exited", data: try beacon.toJson())
        } catch {
            logger.error("Failed to emit the beacon_exited event.", error: error)
        }
    }

    public func actito(_ actitoGeo: ActitoGeo, didRange beacons: [ActitoBeacon], in region: ActitoRegion) {
        do {
            let data: [String: Any] = [
                "region": try region.toJson(),
                "beacons": try beacons.map { try $0.toJson() },
            ]

            EventBroker.instance.dispatchEvent("beacons_ranged", data: data)
        } catch {
            logger.error("Failed to emit the beacons_ranged event.", error: error)
        }
    }

    public func actito(_ actitoGeo: ActitoGeo, didVisit visit: ActitoVisit) {
        do {
            EventBroker.instance.dispatchEvent("visit", data: try visit.toJson())
        } catch {
            logger.error("Failed to emit the visit event.", error: error)
        }
    }

    public func actito(_ actitoGeo: ActitoGeo, didUpdateHeading heading: ActitoHeading) {
        do {
            EventBroker.instance.dispatchEvent("heading_updated", data: try heading.toJson())
        } catch {
            logger.error("Failed to emit the heading_updated event.", error: error)
        }
    }
}

extension ActitoGeoPlugin: CLLocationManagerDelegate {
    public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        handleAuthorizationChange(manager.authorizationStatus)
    }

    private func handleAuthorizationChange(_ authorizationStatus: CLAuthorizationStatus) {
        if authorizationStatus == .notDetermined {
            // When the user changes to "Ask Next Time" via the Settings app.
            UserDefaults.standard.removeObject(forKey: REQUESTED_LOCATION_ALWAYS_KEY)
        }

        guard let requestedPermission = requestedPermission, let requestedPermissionCall = requestedPermissionCall else {
            return
        }

        let status = determinePermissionStatus(requestedPermission, authorizationStatus: authorizationStatus)

        // If status is 'Permanently Denied' we will consider that result as 'Denied' because the permission just changed
        // This will only affect 'When in Use' permission

        if status == .permanentlyDenied {
            requestedPermissionCall.resolve(["result": PermissionStatus.denied.rawValue])
        } else {
            requestedPermissionCall.resolve(["result": status.rawValue])
        }

        self.requestedPermission = nil
        self.requestedPermissionCall = nil
    }
}

extension ActitoGeoPlugin {
    internal enum PermissionGroup: String, CaseIterable {
        case locationWhenInUse = "location_when_in_use"
        case locationAlways = "location_always"
        case bluetoothScan = "bluetooth_scan"
    }

    internal enum PermissionStatus: String, CaseIterable {
        case denied = "denied"
        case granted = "granted"
        case restricted = "restricted"
        case permanentlyDenied = "permanently_denied"
    }
}

extension ActitoGeoPlugin {
    private func addApplicationLaunchListener() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(didFinishLaunching),
            name: UIApplication.didFinishLaunchingNotification,
            object: nil
        )
    }

    private func removeApplicationLaunchListener() {
        NotificationCenter.default.removeObserver(
            self,
            name: UIApplication.didFinishLaunchingNotification,
            object: nil
        )
    }

    @MainActor
    @objc private func didFinishLaunching() {
        removeApplicationLaunchListener()

        updateLoggerConfiguration()
    }

    @MainActor
    private func updateLoggerConfiguration() {
        logger.hasDebugLoggingEnabled = Actito.shared.options?.debugLoggingEnabled ?? false
    }
}
