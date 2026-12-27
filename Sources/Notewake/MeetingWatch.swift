import CoreAudio
import Foundation

/// Notices when another app starts using the microphone, which is what a call looks like. It reads one on/off flag and never any sound.
@MainActor final class MeetingWatch {
    private var was: Bool?
    /// True once, at the moment the microphone turns on for somebody else.
    func started(ours: Bool) -> Bool {
        let now = MeetingWatch.inUse()
        defer { was = now }
        return now && was == false && !ours
    }
    static func inUse() -> Bool {
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr, id != 0 else { return false }
        var on = UInt32(0); size = 4; a.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &on) == noErr && on != 0
    }
}
