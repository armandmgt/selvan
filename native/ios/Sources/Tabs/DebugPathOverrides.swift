import Foundation
import HotwireNative

/// Debug-only additions to the served path configuration. Per the build
/// sequencing for store v1, a native screen's route stays out of the served
/// configuration until its last section has landed on both platforms, so only
/// Debug builds can map a URL to it, locally.
///
/// Switch the native Activités list on with the launch argument
/// `-nativeActivities YES` (`xcrun simctl launch booted fr.armandmgt.velo
/// -nativeActivities YES`), or persistently with `xcrun simctl spawn booted
/// defaults write fr.armandmgt.velo nativeActivities -bool YES`.
struct DebugPathOverrides: Equatable {
    var nativeActivities = false

    static var current: DebugPathOverrides {
        #if DEBUG
        DebugPathOverrides(nativeActivities: UserDefaults.standard.bool(forKey: "nativeActivities"))
        #else
        DebugPathOverrides()
        #endif
    }

    /// The served `properties` for `path`, plus the switched-on rules.
    func properties(for path: String, served properties: PathProperties) -> PathProperties {
        var properties = properties
        if nativeActivities, path == "/activities" {
            properties["view_controller"] = "activities_list"
        }
        return properties
    }
}
