import Foundation
import Synchronization

/// Dónde están adb y scrcpy. Se vuelven a buscar cada vez que se abre el menú, por si se instaló algo.
///
/// Las rutas se leen desde hilos de fondo y se actualizan desde el principal: van en un `Mutex`
/// (antes eran variables estáticas sin protección).
enum Tools {
    enum Kind: Sendable { case adb, scrcpy }

    private struct Paths: Sendable { var adb: String?; var scrcpy: String? }
    private static let paths = Mutex(Paths(adb: locate("adb", sdkSubpath: "platform-tools/adb"),
                                           scrcpy: locate("scrcpy", sdkSubpath: nil)))

    static var adb: String? { paths.withLock { $0.adb } }
    static var scrcpy: String? { paths.withLock { $0.scrcpy } }

    static func relocate() {
        let found = Paths(adb: locate("adb", sdkSubpath: "platform-tools/adb"), scrcpy: locate("scrcpy", sdkSubpath: nil))
        paths.withLock { $0 = found }
    }

    static func installCommand(_ kind: Kind) -> String {
        kind == .adb ? "brew install android-platform-tools" : "brew install scrcpy"
    }

    static func downloadURL(_ kind: Kind) -> URL {
        URL(string: kind == .adb ? "https://developer.android.com/tools/releases/platform-tools"
                                 : "https://github.com/Genymobile/scrcpy")!
    }

    /// Las apps que se abren desde Finder tienen un PATH mínimo: por eso hay rutas fijas.
    private static func candidates(_ name: String, sdkSubpath: String?) -> [String] {
        let env = ProcessInfo.processInfo.environment
        var list: [String] = []
        if let sdkSubpath {
            list += [env["ANDROID_HOME"], env["ANDROID_SDK_ROOT"]].compactMap { $0 }.map { "\($0)/\(sdkSubpath)" }
            list.append("\(NSHomeDirectory())/Library/Android/sdk/\(sdkSubpath)")
        }
        list += ["/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)"]
        list += (env["PATH"] ?? "").split(separator: ":").map { "\($0)/\(name)" }
        return list
    }

    private static func locate(_ name: String, sdkSubpath: String?) -> String? {
        candidates(name, sdkSubpath: sdkSubpath).first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Todas las copias distintas de adb (resolviendo enlaces). Dos versiones distintas se pelean
    /// por el servidor ("server version doesn't match this client").
    static func allADBs() -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for path in candidates("adb", sdkSubpath: "platform-tools/adb")
        where FileManager.default.isExecutableFile(atPath: path) {
            let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            if seen.insert(real).inserted { result.append(path) }
        }
        return result
    }
}
