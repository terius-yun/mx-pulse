import Foundation

/// Held by the one running copy of the app. Two copies would each vibrate the mouse for the same
/// notification and overwrite each other's settings file.
public final class InstanceLock {
    private let descriptor: Int32

    /// `nil` when another running copy already holds the folder. The lock goes away with the
    /// process, so a crash never leaves the folder locked.
    public init?(directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fd = open(directory.appendingPathComponent(".lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        // If the lock file cannot even be opened there is nothing to conclude about other copies.
        if fd >= 0, flock(fd, LOCK_EX | LOCK_NB) != 0 {
            close(fd)
            return nil
        }
        descriptor = fd
    }

    deinit { if descriptor >= 0 { close(descriptor) } }
}
