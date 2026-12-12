import Foundation
import MXPulseCore

// Checks the real mouse and the real log by hand.
//   MXPulseProbe state                      what the mouse reports
//   MXPulseProbe wave 5                     play one waveform
//   MXPulseProbe pattern 2:150,2:400,9:0    play a pattern, waveform:wait pairs
//   MXPulseProbe watch                      print notifications as the log reports them
//   MXPulseProbe measure                    time how long each waveform keeps the mouse busy

func describe(_ state: DeviceState) -> String {
    switch state {
    case .disconnected: return "disconnected"
    case .permissionDenied: return "permissionDenied (Input Monitoring)"
    case .ready(let supported, let enabled):
        return "ready, \(supported.count) waveforms \(supported.sorted()), hapticsEnabled \(enabled)"
    }
}

func waitForMouse(_ device: HIDHapticDevice, seconds: Double = 4) async -> DeviceState {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if case .disconnected = device.state { try? await Task.sleep(nanoseconds: 50_000_000) } else { break }
    }
    return device.state
}

let arguments = Array(CommandLine.arguments.dropFirst())
let device = HIDHapticDevice()
device.start()

Task {
    switch arguments.first {
    case "state":
        print(describe(await waitForMouse(device)))
    case "wave":
        guard arguments.count > 1, let id = UInt8(arguments[1]) else { print("usage: wave <number>"); exit(2) }
        guard case .ready(let supported, _) = await waitForMouse(device) else { print(describe(device.state)); exit(1) }
        guard supported.contains(id) else { print("unsupported: not sent"); exit(0) }
        let started = Date()
        let result = await device.play(id)
        print("\(result) in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
    case "pattern":
        guard arguments.count > 1 else { print("usage: pattern 2:150,2:400,9:0"); exit(2) }
        let steps = arguments[1].split(separator: ",").compactMap { pair -> PatternStep? in
            let parts = pair.split(separator: ":")
            guard parts.count == 2, let w = UInt8(parts[0]), let wait = Int(parts[1]) else { return nil }
            return PatternStep(waveform: w, waitMs: wait)
        }
        guard case .ready = await waitForMouse(device) else { print(describe(device.state)); exit(1) }
        let player = PatternPlayer(device: device, clock: SystemClock())
        let started = Date()
        let report = await player.play(Pattern(id: "probe", name: "probe", steps: steps)) { index, outcome in
            print("step \(index + 1): \(outcome) at \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        }
        print("completed \(report.completed), ignored \(report.ignoredSteps.map { $0 + 1 }), unsupported \(report.unsupportedSteps.map { $0 + 1 })")
    case "watch":
        let source = LogStreamSource()
        signal(SIGINT, SIG_IGN)
        let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        interrupt.setEventHandler { source.stop(); exit(0) }
        interrupt.resume()
        source.start { event in
            let stamp = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withTime, .withColonSeparatorInTime, .withFractionalSeconds])
            print("\(stamp) \(event.appId) \(event.presentation)")
            fflush(stdout)
        }
        try? await Task.sleep(nanoseconds: UInt64.max)
    case "measure":
        // A waveform sent while another is still vibrating comes back "ignored". So: play one,
        // keep sending it again every 20 ms, and the first one that is accepted marks the end.
        guard case .ready(let supported, _) = await waitForMouse(device) else { print(describe(device.state)); exit(1) }
        for id in supported.sorted() {
            var samples: [Int] = []
            for _ in 0..<3 {
                guard await device.play(id) == .played else { continue }
                let started = Date()
                while true {
                    try? await Task.sleep(nanoseconds: 20_000_000)
                    let sentAt = Date()
                    let result = await device.play(id)
                    if result == .played { samples.append(Int(sentAt.timeIntervalSince(started) * 1000)); break }
                    if result == .failed || Date().timeIntervalSince(started) > 6 { break }
                }
                try? await Task.sleep(nanoseconds: 2_500_000_000)   // let the probe's own vibration end
            }
            let name = WaveformCatalog.info(id)?.name ?? "?"
            let median = samples.sorted().dropFirst(samples.count / 2).first.map(String.init) ?? "-"
            print("\(id)\t\(name)\t\(median) ms\t\(samples)")
            fflush(stdout)
        }
    default:
        print("usage: MXPulseProbe state | wave <number> | pattern <w:wait,...> | watch | measure")
        exit(2)
    }
    exit(0)
}
RunLoop.main.run()
