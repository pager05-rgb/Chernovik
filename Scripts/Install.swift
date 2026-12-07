import AppKit
import Darwin

struct InstallationError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

func verify(_ url: URL, strict: Bool) throws {
    let signature = Process()
    signature.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    signature.arguments = (strict ? ["--verify", "--strict"] : ["--verify"]) + [url.path]
    try signature.run()
    signature.waitUntilExit()
    guard signature.terminationStatus == 0 else {
        throw InstallationError(message: "Code signature verification failed.")
    }
}

func install() throws {
    let id = "org.chernovik.mac"
    guard CommandLine.arguments.count == 3 else {
        throw InstallationError(message: "Pass the built app and the destination folder.")
    }
    let source = URL(fileURLWithPath: CommandLine.arguments[1])
    let directory = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    let destination = directory.appendingPathComponent("Chernovik.app", isDirectory: true)
    let files = FileManager.default
    guard Bundle(url: source)?.bundleIdentifier == id else {
        throw InstallationError(message: "The selected bundle is not Chernovik.")
    }
    guard NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else {
        throw InstallationError(message: "Quit Chernovik with Command-Q before updating.")
    }
    try verify(source, strict: false)
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    let oldExists = files.fileExists(atPath: destination.path)
    if oldExists {
        let values = try destination.resourceValues(forKeys: [.isSymbolicLinkKey])
        guard values.isSymbolicLink != true, Bundle(url: destination)?.bundleIdentifier == id else {
            throw InstallationError(message: "The destination is occupied by another app or a symlink.")
        }
    }
    let staging = directory.appendingPathComponent(".chernovik-install-\(UUID().uuidString)", isDirectory: true)
    try files.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? files.removeItem(at: staging) }

    let staged = staging.appendingPathComponent("Chernovik.app", isDirectory: true)
    try files.copyItem(at: source, to: staged)
    // A file provider can attach Finder metadata to the copied outer directory.
    // Leave all other attributes, including any quarantine marker, alone.
    if removexattr(staged.path, "com.apple.FinderInfo", 0) != 0 && errno != ENOATTR {
        throw InstallationError(message: "Could not remove Finder metadata from the staged copy.")
    }
    try verify(staged, strict: true)
    // Both paths are on the same volume. On update, swap the two bundle directories in one operation.
    let flags = oldExists ? UInt32(RENAME_SWAP) : UInt32(RENAME_EXCL)
    guard renameatx_np(AT_FDCWD, staged.path, AT_FDCWD, destination.path, flags) == 0 else {
        let code = errno
        throw InstallationError(message: "Could not install the app (code \(code)).")
    }
    print(destination.path)
}

do {
    try install()
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
