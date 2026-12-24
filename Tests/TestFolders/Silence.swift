import Darwin

@_silgen_name("bootstrap_look_up") private func lookUp(_ from: mach_port_t, _ name: UnsafePointer<CChar>, _ port: UnsafeMutablePointer<mach_port_t>) -> kern_return_t

/// Tests make no sound. `make test` runs them in a sandbox (scripts/silent.sb) that keeps them away from all that plays one.
public enum Silence {
    /// False if the alert sound could be heard. It only asks for the way there and plays nothing.
    public static let isKept: Bool = {
        var from = mach_port_t(), port = mach_port_t()
        guard task_get_special_port(mach_task_self_, TASK_BOOTSTRAP_PORT, &from) == KERN_SUCCESS else { return false }
        return lookUp(from, "com.apple.audio.SystemSoundServer-OSX", &port) != KERN_SUCCESS
    }()
    public static func check() {
        if !isKept { fatalError("Run the tests with `make test`; without it they could play the alert sound of the Mac") }
    }
}
