import Foundation

struct EnvPreset {
    static func flutterAndroid(baseWorkspace: URL) -> [String:String] {
        var env: [String:String] = [:]
        let androidHome = ProcessInfo.processInfo.environment["ANDROID_HOME"] ?? "/opt/android/sdk"
        let gradleHome = ProcessInfo.processInfo.environment["GRADLE_USER_HOME"] ?? "\(NSHomeDirectory())/.gradle"
        let pubCache = ProcessInfo.processInfo.environment["PUB_CACHE"] ?? "\(NSHomeDirectory())/.pub-cache"
        env["ANDROID_HOME"] = androidHome
        env["GRADLE_USER_HOME"] = gradleHome
        env["PUB_CACHE"] = pubCache
        env["PATH"] = "\(baseWorkspace.path)/flutter/bin:" + (ProcessInfo.processInfo.environment["PATH"] ?? "")
        return env
    }
}