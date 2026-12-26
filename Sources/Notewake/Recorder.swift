import AVFoundation
import CoreAudio
import NotewakeKit
import Speech

/// One voice lane: audio in, timed text out, transcribed by Apple's on-device model.
final class Lane: @unchecked Sendable {
    let speaker: Speaker
    private let analyzer: SpeechAnalyzer, format: AVAudioFormat
    private let feed: AsyncStream<AnalyzerInput>.Continuation
    private var converter: AVAudioConverter?
    private var reader: Task<Void, Never>?

    init(_ speaker: Speaker, locale: Locale, offset: Double, terms: [String], heard: @escaping @Sendable (Speaker, Double, String, Bool) -> Void) async throws {
        self.speaker = speaker
        guard SpeechTranscriber.isAvailable else { throw EngineError("Apple's on-device transcription is not available on this Mac.") }
        guard let loc = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { throw EngineError("On-device transcription does not support this language yet.") }
        let t = SpeechTranscriber(locale: loc, preset: .timeIndexedProgressiveTranscription)
        if let need = try await AssetInventory.assetInstallationRequest(supporting: [t]) { try await need.downloadAndInstall() }
        guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else { throw EngineError("No audio format fits the transcriber.") }
        format = f; analyzer = SpeechAnalyzer(modules: [t])
        let (stream, c) = AsyncStream.makeStream(of: AnalyzerInput.self); feed = c
        reader = Task {
            do {
                for try await r in t.results {
                    let text = String(r.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty { heard(speaker, offset + max(0, r.range.start.seconds), text, r.isFinal) }
                }
            } catch { NSLog("Notewake transcriber stopped: \(error)") }
        }
        if !terms.isEmpty { let c = AnalysisContext(); c.contextualStrings[.general] = terms; try await analyzer.setContext(c) }
        try await analyzer.start(inputSequence: stream)
    }

    func hear(_ b: AVAudioPCMBuffer) {
        guard b.frameLength > 0 else { return }
        if converter == nil || converter!.inputFormat != b.format { converter = AVAudioConverter(from: b.format, to: format); converter?.primeMethod = .none }
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * format.sampleRate / b.format.sampleRate) + 32) else { return }
        var given = false, err: NSError?
        converter.convert(to: out, error: &err) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true; status.pointee = .haveData; return b
        }
        if err == nil, out.frameLength > 0 { feed.yield(AnalyzerInput(buffer: out)) }
    }
    func finish() async {
        feed.finish()
        try? await analyzer.finalizeAndFinishThroughEndOfInput()
        await reader?.value
    }
}

/// Everything the Mac is playing, through a Core Audio tap. No bot joins the call and no screen is recorded.
final class SystemAudio: @unchecked Sendable {
    private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown), proc: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "notewake.tap")

    private func check(_ s: OSStatus, _ what: String) throws { if s != noErr { throw EngineError("Could not \(what) (\(s)). Allow System Audio Recording for Notewake in System Settings, Privacy & Security.") } }

    func start(_ heard: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        var d = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        #if DEBUG
        // Rehearsals speak the "You" side into a virtual microphone; listening to one output keeps it out of "Them".
        if let only = ProcessInfo.processInfo.environment["NOTEWAKE_ONLY_OUTPUT"] { d = CATapDescription(excludingProcesses: [], deviceUID: only, stream: 0) }
        #endif
        d.uuid = UUID(); d.isPrivate = true; d.muteBehavior = .unmuted; d.name = "Notewake"
        try check(AudioHardwareCreateProcessTap(d, &tap), "listen to the Mac's sound")
        do {
            var out = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
            var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
            try check(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &out), "find the speakers")
            var uid: CFString = "" as CFString; size = UInt32(MemoryLayout<CFString>.size); a.mSelector = kAudioDevicePropertyDeviceUID
            try check(withUnsafeMutablePointer(to: &uid) { AudioObjectGetPropertyData(out, &a, 0, nil, &size, $0) }, "name the speakers")
            let make: [String: Any] = [kAudioAggregateDeviceNameKey: "Notewake", kAudioAggregateDeviceUIDKey: UUID().uuidString, kAudioAggregateDeviceMainSubDeviceKey: uid,
                                       kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
                                       kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
                                       kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: d.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]]]
            try check(AudioHardwareCreateAggregateDevice(make as CFDictionary, &device), "open the sound tap")
            var asbd = AudioStreamBasicDescription(); size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size); a.mSelector = kAudioTapPropertyFormat
            try check(AudioObjectGetPropertyData(tap, &a, 0, nil, &size, &asbd), "read the sound format")
            guard let f = AVAudioFormat(streamDescription: &asbd) else { throw EngineError("The Mac's sound format is not supported.") }
            try check(AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { _, input, _, _, _ in
                guard let view = AVAudioPCMBuffer(pcmFormat: f, bufferListNoCopy: input, deallocator: nil),
                      let copy = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: max(1, view.frameLength)) else { return }
                copy.frameLength = view.frameLength
                let src = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: view.audioBufferList)), dst = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
                for (s, d) in zip(src, dst) { if let a = s.mData, let b = d.mData { memcpy(b, a, Int(min(s.mDataByteSize, d.mDataByteSize))) } }
                heard(copy)
            }, "read the sound")
            try check(AudioDeviceStart(device, proc), "start listening")
        } catch { stop(); throw error }
    }
    func stop() {
        if device != kAudioObjectUnknown {
            if let proc { AudioDeviceStop(device, proc); AudioDeviceDestroyIOProcID(device, proc) }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        proc = nil; device = AudioObjectID(kAudioObjectUnknown); tap = AudioObjectID(kAudioObjectUnknown)
    }
    deinit { stop() }
}

/// The Mac's microphones, for the picker. Core Audio is asked directly so virtual devices show up too.
enum Microphones {
    static func all() -> [(uid: String, name: String)] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices.map { ($0.uniqueID, $0.localizedName) }
    }
    static func id(_ uid: String) -> AudioDeviceID? {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var u = uid as CFString, d = AudioDeviceID(0), n = UInt32(MemoryLayout<AudioDeviceID>.size)
        let s = withUnsafeMutablePointer(to: &u) { AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, UInt32(MemoryLayout<CFString>.size), $0, &n, &d) }
        return s == noErr && d != kAudioObjectUnknown ? d : nil
    }
}

/// Microphone plus the Mac's sound, each in its own lane.
final class Recorder: @unchecked Sendable {
    private let engine = AVAudioEngine(), system = SystemAudio()
    private var lanes: [Lane] = []
    private let lock = NSLock()
    private var peak: Float = 0
    private(set) var warnings: [String] = []

    /// Loudest moment since the last call, 0...1.
    func level() -> Float { lock.withLock { let p = peak; peak = 0; return p } }
    private func measure(_ b: AVAudioPCMBuffer) {
        guard let d = b.floatChannelData?[0], b.frameLength > 0 else { return }
        var sum: Float = 0; for i in 0..<Int(b.frameLength) { sum += d[i * b.stride] * d[i * b.stride] }
        let v = min(1, sqrt(sum / Float(b.frameLength)) * 5)
        lock.withLock { peak = max(peak, v) }
    }

    func start(locale: Locale, offset: Double, terms: [String] = [], mic useMic: Bool, device: String = "", heard: @escaping @Sendable (Speaker, Double, String, Bool) -> Void) async throws {
        warnings = []
        do {
            let them = try await Lane(.them, locale: locale, offset: offset, terms: terms, heard: heard)
            try system.start { [weak self] b in self?.measure(b); them.hear(b) }
            lanes.append(them)
        } catch { warnings.append(error.localizedDescription) }
        if useMic {
            if await AVCaptureDevice.requestAccess(for: .audio), AVCaptureDevice.default(for: .audio) != nil {
                do {
                    let you = try await Lane(.you, locale: locale, offset: offset, terms: terms, heard: heard)
                    if !device.isEmpty {
                        if var d = Microphones.id(device), let unit = engine.inputNode.audioUnit,
                           AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &d, UInt32(MemoryLayout<AudioDeviceID>.size)) == noErr {}
                        else { warnings.append("The microphone you picked is not connected. Using the Mac's default.") }
                    }
                    let f = engine.inputNode.outputFormat(forBus: 0)
                    guard f.sampleRate > 0, f.channelCount > 0 else { throw EngineError("The microphone is not ready.") }
                    engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: f) { [weak self] b, _ in self?.measure(b); you.hear(b) }
                    engine.prepare(); try engine.start(); lanes.append(you)
                } catch { engine.inputNode.removeTap(onBus: 0); warnings.append("Microphone: \(error.localizedDescription)") }
            } else { warnings.append("No microphone. Recording the Mac's sound only.") }
        }
        if lanes.isEmpty { throw EngineError(warnings.joined(separator: "\n")) }
    }
    func stop() async {
        system.stop()
        if engine.isRunning { engine.inputNode.removeTap(onBus: 0); engine.stop() }
        for l in lanes { await l.finish() }
        lanes = []
    }
}

/// Transcribes a finished recording from disk.
func transcribe(file url: URL, locale: Locale, terms: [String] = []) async throws -> (lines: [Line], duration: Double, levels: [Float]) {
    let file = try AVAudioFile(forReading: url)
    guard let loc = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { throw EngineError("On-device transcription does not support this language yet.") }
    let t = SpeechTranscriber(locale: loc, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
    if let need = try await AssetInventory.assetInstallationRequest(supporting: [t]) { try await need.downloadAndInstall() }
    let a = SpeechAnalyzer(modules: [t])
    if !terms.isEmpty { let c = AnalysisContext(); c.contextualStrings[.general] = terms; try await a.setContext(c) }
    async let collected: [Line] = {
        var out: [Line] = []
        for try await r in t.results where r.isFinal {
            let s = String(r.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { out.append(Line(start: r.range.start.seconds, speaker: .them, text: s)) }
        }
        return out
    }()
    if let end = try await a.analyzeSequence(from: file) { try await a.finalizeAndFinish(through: end) } else { await a.cancelAndFinishNow() }
    let lines = try await collected
    file.framePosition = 0
    var levels: [Float] = []
    let per = AVAudioFrameCount(file.processingFormat.sampleRate)
    while file.framePosition < file.length, let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: per) {
        try file.read(into: b, frameCount: per); guard b.frameLength > 0, let d = b.floatChannelData?[0] else { break }
        var sum: Float = 0; for i in 0..<Int(b.frameLength) { sum += d[i * b.stride] * d[i * b.stride] }
        levels.append(min(1, sqrt(sum / Float(b.frameLength)) * 5))
    }
    return (lines, Double(file.length) / file.processingFormat.sampleRate, levels)
}
