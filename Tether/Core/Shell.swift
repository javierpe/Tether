import Foundation
import Synchronization

/// Corre un programa y espera su salida, con un límite de tiempo. Bloquea: llamar en segundo plano.
///
/// Antes, `adb` sin límite podía quedarse colgado (por ejemplo `adb connect` a un teléfono que ya
/// no está en la red) y congelaba el escaneo para siempre.
enum Shell {
    struct Result: Sendable {
        let status: Int32
        let output: String
        let timedOut: Bool
    }

    static func run(_ path: String, _ args: [String], timeout: TimeInterval = 10,
                    environment: [String: String]? = nil) -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        if let environment { process.environment = environment }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice

        let buffer = Mutex(Data())
        let eof = DispatchSemaphore(value: 0)
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                eof.signal()
            } else {
                buffer.withLock { $0.append(chunk) }
            }
        }
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }

        do { try process.run() } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return Result(status: -1, output: error.localizedDescription, timedOut: false)
        }

        var timedOut = false
        if done.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            if done.wait(timeout: .now() + 1) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = done.wait(timeout: .now() + 1)
            }
        }
        // Espera el final de la salida, pero no para siempre: un proceso hijo (como el servidor
        // de adb) podría heredar el pipe y dejarlo abierto.
        _ = eof.wait(timeout: .now() + 0.5)
        pipe.fileHandleForReading.readabilityHandler = nil
        let data = buffer.withLock { $0 }
        return Result(status: timedOut ? -1 : process.terminationStatus,
                      output: String(decoding: data, as: UTF8.self), timedOut: timedOut)
    }
}
