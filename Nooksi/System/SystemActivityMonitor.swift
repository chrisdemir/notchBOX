import AppKit
import CoreAudio
import CoreGraphics
import Darwin
import Foundation
import IOKit.ps

private func nooksiPowerSourceChanged(_ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let monitor = Unmanaged<SystemActivityMonitor>.fromOpaque(context).takeUnretainedValue()
    Task { @MainActor in monitor.refreshPowerStatus(emitChanges: true) }
}

struct SystemAudioSnapshot: Equatable, Sendable {
    var deviceID: UInt32 = 0
    var deviceName = "Nicht verfügbar"
    var volume = 0.0
    var isMuted = false
    var canSetVolume = false
    var transport = AudioOutputTransport.unknown
    static let unavailable = Self()
}

enum AudioOutputTransport: String, Sendable {
    case builtIn, headphones, bluetooth, usb, airPlay, hdmi, unknown
    var symbol: String {
        switch self {
        case .builtIn: "macbook.and.iphone"
        case .headphones: "headphones"
        case .bluetooth: "wave.3.right"
        case .usb: "cable.connector"
        case .airPlay: "airplayaudio"
        case .hdmi: "display"
        case .unknown: "speaker.wave.2"
        }
    }
}

struct AudioOutputDevice: Identifiable, Equatable, Sendable {
    let id: UInt32
    let name: String
}

/// Compatibility bridge for brightness. macOS exposes no public API for reading another display's
/// current brightness, so all optional DisplayServices use is confined to this replaceable type.
@MainActor
private final class BrightnessCompatibilityBridge {
    var onChange: ((Double) -> Void)?
    private var observers: [NSObjectProtocol] = []
    private var handle: UnsafeMutableRawPointer?
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private var getter: GetBrightness?

    func start() {
        handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
        if let handle, let symbol = dlsym(handle, "DisplayServicesGetBrightness") {
            getter = unsafeBitCast(symbol, to: GetBrightness.self)
        }
        let center = DistributedNotificationCenter.default()
        for name in ["com.apple.BezelServices.BrightnessChanged", "com.apple.BrightnessChanged"] {
            observers.append(center.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(30))
                    guard let self else { return }
                    self.onChange?(self.currentValue())
                }
            })
        }
    }

    func stop() {
        observers.forEach(DistributedNotificationCenter.default().removeObserver)
        observers.removeAll(); getter = nil
        if let handle { dlclose(handle) }
        handle = nil
    }

    func currentValue() -> Double {
        var value: Float = 0
        return getter?(CGMainDisplayID(), &value) == 0 ? Double(value) : 0
    }
}

@MainActor
final class SystemActivityMonitor {
    var onActivity: ((ActivityDescriptor) -> Void)?
    var onAudioSnapshot: ((SystemAudioSnapshot) -> Void)?
    private var eventMonitor: Any?
    private let brightnessBridge = BrightnessCompatibilityBridge()
    private var audioDevice = AudioDeviceID(0)
    private var audioListener: AudioObjectPropertyListenerBlock?
    private var defaultDeviceListener: AudioObjectPropertyListenerBlock?
    private var powerRunLoopSource: CFRunLoopSource?
    private var lastBatteryLevel: Int?
    private var lastChargingState: Bool?
    private var defaultDeviceAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    private var volumeAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private var muteAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    func start() {
        brightnessBridge.onChange = { [weak self] value in self?.emit(.brightness, value: value) }
        brightnessBridge.start()
        startAudioListener()
        startPowerListener()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
    }

    func stop() {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
        brightnessBridge.stop()
        stopAudioListener()
        stopPowerListener()
    }

    private func handle(_ event: NSEvent) {
        let key = (event.data1 & 0xFFFF0000) >> 16
        switch key {
        case 0, 1: emit(.brightness, value: brightnessBridge.currentValue())
        case 7: emit(.mute, value: currentVolume())
        case 2, 3: emit(.volume, value: currentVolume())
        default: break
        }
    }

    private func emit(_ kind: SystemActivityKind, value: Double) {
        let subtitle = kind == .audioDevice ? currentAudioSnapshot().deviceName : ""
        onActivity?(.system(kind: kind, value: value, subtitle: subtitle))
    }

    private func startAudioListener() {
        let defaultListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                let previousDevice = self.audioDevice
                self.attachAudioDevice()
                if previousDevice != 0, previousDevice != self.audioDevice { self.emit(.audioDevice, value: 1) }
                self.onAudioSnapshot?(self.currentAudioSnapshot())
            }
        }
        defaultDeviceListener = defaultListener
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultDeviceAddress, .main, defaultListener)
        attachAudioDevice()
    }

    private func startPowerListener() {
        guard powerRunLoopSource == nil,
              let source = IOPSNotificationCreateRunLoopSource(
                nooksiPowerSourceChanged,
                Unmanaged.passUnretained(self).toOpaque()
              )?.takeRetainedValue() else { return }
        powerRunLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        refreshPowerStatus(emitChanges: false)
    }

    private func stopPowerListener() {
        guard let powerRunLoopSource else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), powerRunLoopSource, .defaultMode)
        self.powerRunLoopSource = nil
    }

    fileprivate func refreshPowerStatus(emitChanges: Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
              let source = sources.first,
              let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
              let current = description[kIOPSCurrentCapacityKey] as? Int,
              let maximum = description[kIOPSMaxCapacityKey] as? Int,
              maximum > 0 else { return }
        let level = Int((Double(current) / Double(maximum) * 100).rounded())
        let charging = description[kIOPSIsChargingKey] as? Bool ?? false
        if emitChanges {
            if let previous = lastChargingState, previous != charging { emit(.charging, value: charging ? 1 : 0) }
            if let previous = lastBatteryLevel,
               abs(previous - level) >= 5 || [20, 10, 5].contains(level) {
                emit(.battery, value: Double(level) / 100)
            }
        }
        lastBatteryLevel = level
        lastChargingState = charging
    }

    private func attachAudioDevice() {
        removeAudioDeviceListeners()
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultDeviceAddress, 0, nil, &size, &audioDevice) == noErr, audioDevice != 0 else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] count, addresses in
            let muteChanged = (0..<Int(count)).contains { addresses[$0].mSelector == kAudioDevicePropertyMute }
            Task { @MainActor in
                guard let self else { return }
                self.emit(muteChanged ? .mute : .volume, value: muteChanged ? (self.muted() ? 0 : self.currentVolume()) : self.currentVolume())
                self.onAudioSnapshot?(self.currentAudioSnapshot())
            }
        }
        audioListener = listener
        AudioObjectAddPropertyListenerBlock(audioDevice, &volumeAddress, .main, listener)
        AudioObjectAddPropertyListenerBlock(audioDevice, &muteAddress, .main, listener)
        onAudioSnapshot?(currentAudioSnapshot())
    }

    private func stopAudioListener() {
        removeAudioDeviceListeners()
        if let defaultDeviceListener {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultDeviceAddress, .main, defaultDeviceListener)
        }
        defaultDeviceListener = nil
    }

    private func removeAudioDeviceListeners() {
        guard audioDevice != 0, let audioListener else { return }
        AudioObjectRemovePropertyListenerBlock(audioDevice, &volumeAddress, .main, audioListener)
        AudioObjectRemovePropertyListenerBlock(audioDevice, &muteAddress, .main, audioListener)
        self.audioListener = nil; audioDevice = 0
    }

    func currentVolume() -> Double {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else { return 0 }
        address = .init(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var value: Float32 = 0; size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? Double(value) : 0
    }

    @discardableResult
    func setVolume(_ value: Double) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else { return false }
        address = volumeAddress
        var settable = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue else { return false }
        var clamped = Float32(min(max(value, 0), 1)); size = UInt32(MemoryLayout<Float32>.size)
        let success = AudioObjectSetPropertyData(device, &address, 0, nil, size, &clamped) == noErr
        if success { onAudioSnapshot?(currentAudioSnapshot()) }
        return success
    }

    func setMuted(_ muted: Bool) -> Bool {
        guard audioDevice != 0 else { return false }
        var address = muteAddress, settable = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(audioDevice, &address, &settable) == noErr, settable.boolValue else { return false }
        var value: UInt32 = muted ? 1 : 0
        let success = AudioObjectSetPropertyData(audioDevice, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
        if success { onAudioSnapshot?(currentAudioSnapshot()) }
        return success
    }

    func currentAudioSnapshot() -> SystemAudioSnapshot {
        let device = currentOutputDevice()
        guard device != 0 else { return .unavailable }
        var volume = volumeAddress
        var settable = DarwinBoolean(false)
        let canSet = AudioObjectIsPropertySettable(device, &volume, &settable) == noErr && settable.boolValue
        return .init(
            deviceID: device,
            deviceName: deviceName(device),
            volume: currentVolume(),
            isMuted: muted(),
            canSetVolume: canSet,
            transport: deviceTransport(device)
        )
    }

    func outputDevices() -> [AudioOutputDevice] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices) == noErr else { return [] }
        return devices.compactMap { device in
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &streamSize) == noErr, streamSize > 0 else { return nil }
            return AudioOutputDevice(id: device, name: deviceName(device))
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func selectOutputDevice(_ id: UInt32) -> Bool {
        var address = defaultDeviceAddress
        var device = AudioDeviceID(id)
        let success = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &device) == noErr
        if success { attachAudioDevice() }
        return success
    }

    private func currentOutputDevice() -> AudioDeviceID {
        var address = defaultDeviceAddress
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else { return 0 }
        return device
    }

    private func deviceName(_ device: AudioDeviceID) -> String {
        var address = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr,
              let name else { return "Unbekannt" }
        return name.takeUnretainedValue() as String
    }

    private func deviceTransport(_ device: AudioDeviceID) -> AudioOutputTransport {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return .unknown }
        switch value {
        case kAudioDeviceTransportTypeBuiltIn: return .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return .bluetooth
        case kAudioDeviceTransportTypeUSB: return .usb
        case kAudioDeviceTransportTypeAirPlay: return .airPlay
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return .hdmi
        default:
            return deviceName(device).localizedCaseInsensitiveContains("Kopfhörer") ? .headphones : .unknown
        }
    }

    private func muted() -> Bool {
        guard audioDevice != 0 else { return false }
        var address = muteAddress, value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(audioDevice, &address, 0, nil, &size, &value) == noErr && value != 0
    }
}

extension SystemActivityMonitor: ActivitySource {}
