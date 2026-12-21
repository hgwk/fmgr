import AppKit
import Darwin
import FmgrCore

let cliArgs = Array(CommandLine.arguments.dropFirst()).filter { !$0.hasPrefix("-psn_") }
if !cliArgs.isEmpty {
    let bundleID = "com.hgwk.fmgr"
    let env = FmgrCLIEnvironment(
        store: SessionStore(),
        currentDirectory: FileManager.default.currentDirectoryPath,
        isGUIRunning: {
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .contains { $0.processIdentifier != getpid() }
        },
        sendRemote: { command in
            guard let data = try? JSONEncoder().encode(command),
                  let json = String(data: data, encoding: .utf8) else { return false }
            DistributedNotificationCenter.default().postNotificationName(
                NSNotification.Name(RemoteCommand.notificationName),
                object: nil,
                userInfo: ["payload": json],
                deliverImmediately: true
            )
            return true
        },
        launchGUI: {
            let bundlePath = Bundle.main.bundleURL.path
            let appPath = bundlePath.hasSuffix(".app") ? bundlePath : "/Applications/fmgr.app"
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            proc.arguments = [appPath]
            do { try proc.run(); return true } catch { return false }
        }
    )
    let result = FmgrCLIRunner.run(arguments: cliArgs, env: env)
    if !result.stdout.isEmpty {
        FileHandle.standardOutput.write(Data(result.stdout.utf8))
    }
    if !result.stderr.isEmpty {
        FileHandle.standardError.write(Data(result.stderr.utf8))
    }
    exit(result.exitCode)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)

let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate

app.run()
