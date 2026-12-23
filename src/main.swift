// main.swift — run the app, or answer one command and exit.
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
if CommandLineTool.run(Array(CommandLine.arguments.dropFirst())) == nil {
    MainActor.assumeIsolated {
        UserDefaults.standard.register(defaults: Extras.defaults)
        let ring = App()
        Extras.install(in: ring)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = ring
        withExtendedLifetime(ring) { app.run() }
    }
}
