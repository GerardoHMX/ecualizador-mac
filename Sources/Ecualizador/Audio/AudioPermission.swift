import Foundation

/// Permiso de macOS para grabar el audio del sistema (servicio TCC «AudioCapture»).
///
/// Sin este permiso, un process tap entrega silencio y, como el audio original queda silenciado
/// mientras se captura, la persona se queda sin sonido. macOS no tiene una API pública para
/// consultarlo, así que se usan las funciones de TCC.framework (las mismas que usan otras apps
/// de captura de audio). Si no están disponibles, `status()` devuelve nil y la app sigue como antes.
enum AudioPermission {
    enum Status { case granted, denied, unknown }

    private static let service = "kTCCServiceAudioCapture" as CFString
    private static let handle = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW)

    private typealias PreflightFn = @convention(c) (CFString, CFDictionary?) -> Int
    private typealias RequestFn = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void

    /// Estado actual sin preguntar a la persona. nil = no se pudo consultar.
    static func status() -> Status? {
        guard let handle, let sym = dlsym(handle, "TCCAccessPreflight") else { return nil }
        let preflight = unsafeBitCast(sym, to: PreflightFn.self)
        switch preflight(service, nil) {
        case 0: return .granted
        case 1: return .denied
        default: return .unknown
        }
    }

    /// Muestra el aviso de macOS (sólo si todavía no hay respuesta). Llama `done` en el hilo principal.
    static func request(_ done: @escaping (Bool) -> Void) {
        guard let handle, let sym = dlsym(handle, "TCCAccessRequest") else { done(true); return }
        let request = unsafeBitCast(sym, to: RequestFn.self)
        request(service, nil) { granted in DispatchQueue.main.async { done(granted) } }
    }

    /// Abre Ajustes del Sistema en Privacidad › Grabación de pantalla y audio del sistema.
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
}
