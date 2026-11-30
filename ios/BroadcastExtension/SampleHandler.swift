//
//  SampleHandler.swift
//  BroadcastExtension
//
//  RPBroadcastSampleHandler subclass that captures the screen, encodes it
//  with VideoToolbox and ships it to the PC over TCP.
//
//  The extension is memory-limited (50 MB on most devices) and is killed if
//  it grows past that, so everything here is built to avoid allocation:
//  a single persistent VTCompressionSession, a reused CVPixelBuffer pool,
//  and a bounded send queue that drops frames instead of buffering them.
//

import ReplayKit
import VideoToolbox
import CoreMedia
import CoreVideo
import AVFoundation
import AudioToolbox
import Network
import UIKit
import os.log

final class SampleHandler: RPBroadcastSampleHandler {

    // ---------------------------------------------------------------- config

    /// Filled in by the app through the shared app group before the user
    /// taps "Start Broadcast". Falls back to a sane default so a forgotten
    /// write never leaves the user with a silent extension.
    private struct Config {
        var host: String = "192.168.1.2"
        var port: UInt16 = 9911
        var bitrate: Int = 8_000_000
        var fps: Int = 60
        var audioEnabled: Bool = true
    }

    private let appGroup = "group.com.pcmxmaxgod.cast"
    private let configKey = "pcmx.cast.config"

    // ---------------------------------------------------------------- state

    private var config = Config()
    private var connection: NWConnection?
    private let sendQueue = DispatchQueue(label: "pcmx.send")
    private let encodeQueue = DispatchQueue(label: "pcmx.encode")

    private var compressionSession: VTCompressionSession?
    private var encodeWidth: Int32 = 0
    private var encodeHeight: Int32 = 0
    private var frameIndex: Int64 = 0
    private var startedAt = CFAbsoluteTimeGetCurrent()

    private var aacConverter: AudioConverterRef?
    private var aacStreamDescription: AudioStreamBasicDescription?
    private var aacPrimed = false

    private var connected = false
    private var pendingFrames = 0
    private let maxPendingFrames = 4

    private let log = OSLog(subsystem: "com.pcmxmaxgod.cast", category: "broadcast")

    // ------------------------------------------------------------ lifecycle

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        loadConfig()
        connect()

        os_log("broadcast started, target %{public}@:%d",
               log: log, type: .info, config.host, Int(config.port))
    }

    override func broadcastPaused() {
        os_log("broadcast paused", log: log, type: .info)
    }

    override func broadcastResumed() {
        os_log("broadcast resumed", log: log, type: .info)
    }

    override func broadcastFinished() {
        teardown()
        os_log("broadcast finished", log: log, type: .info)
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer,
                                      with sampleBufferType: RPSampleBufferType) {
        switch sampleBufferType {
        case .video:
            handleVideo(sampleBuffer)
        case .audioApp, .audioMic:
            guard config.audioEnabled else { return }
            handleAudio(sampleBuffer)
        @unknown default:
            break
        }
    }

    // --------------------------------------------------------------- config

    private func loadConfig() {
        guard let defaults = UserDefaults(suiteName: appGroup),
              let raw = defaults.dictionary(forKey: configKey) else { return }
        var cfg = Config()
        if let host = raw["host"] as? String, !host.isEmpty { cfg.host = host }
        if let port = raw["port"] as? Int, (1...65535).contains(port) { cfg.port = UInt16(port) }
        if let bitrate = raw["bitrate"] as? Int, bitrate > 0 { cfg.bitrate = bitrate }
        if let fps = raw["fps"] as? Int, fps > 0 { cfg.fps = fps }
        if let audio = raw["audio"] as? Bool { cfg.audioEnabled = audio }
        config = cfg
    }

    // ------------------------------------------------------------ transport

    private func connect() {
        let host = NWEndpoint.Host(config.host)
        let port = NWEndpoint.Port(rawValue: config.port) ?? 9911
        let params = NWParameters.tcp

        // The stream is latency-sensitive: never let Nagle coalesce frames.
        if let tcp = params.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcp.noDelay = true
            tcp.connectionTimeout = 5
        }

        let conn = NWConnection(host: host, port: port, using: params)
        connection = conn

        conn.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                self.connected = true
                self.sendHello()
                os_log("connected to %{public}@:%d", log: self.log, type: .info,
                       self.config.host, Int(self.config.port))
            case .failed(let error):
                self.connected = false
                os_log("connection failed: %{public}@", log: self.log, type: .error,
                       String(describing: error))
                self.finishBroadcast(reason: "lost connection to the PC")
            case .cancelled:
                self.connected = false
            default:
                break
            }
        }

        conn.start(queue: sendQueue)
    }

    private func send(_ frame: Frame) {
        guard let conn = connection, connected else { return }
        let data = frame.encode()
        conn.send(content: data, completion: .contentProcessed { _ in })
    }

    private func sendHello() {
        // Use the same compatibility accessors as the app so a device on
        // iOS 15 reports the same geometry a device on iOS 27 does.
        let bounds = Compat.screenBounds()
        let scale = Compat.screenScale()
        let hello: [String: Any] = [
            "v": 1,
            "device": deviceIdentifier(),
            "name": UIDevice.current.name,
            "width": Int(bounds.width * scale),
            "height": Int(bounds.height * scale),
            "scale": Double(scale),
            "orientation": bounds.height >= bounds.width ? "portrait" : "landscape",
            "codec": "h264",
            "fps": config.fps,
            "bitrate": config.bitrate,
            "audio": config.audioEnabled,
            "touch": false,
            "ios": Compat.systemVersion(),
        ]
        guard let payload = try? JSONSerialization.data(withJSONObject: hello) else { return }
        send(Frame(type: .hello, ptsMs: 0, payload: payload))
    }

    private func deviceIdentifier() -> String {
        return Compat.machineIdentifier()
    }

    private func finishBroadcast(reason: String) {
        let payload = reason.data(using: .utf8) ?? Data()
        send(Frame(type: .bye, ptsMs: nowMs(), payload: payload))
        let error = NSError(
            domain: "com.pcmxmaxgod.cast",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: reason]
        )
        finishBroadcastWithError(error)
    }

    private func nowMs() -> UInt32 {
        let elapsed = CFAbsoluteTimeGetCurrent() - startedAt
        return UInt32(max(0, elapsed * 1000))
    }

    private func teardown() {
        send(Frame(type: .bye, ptsMs: nowMs(), payload: Data()))
        connection?.cancel()
        connection = nil
        connected = false

        if let session = compressionSession {
            VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
            VTCompressionSessionInvalidate(session)
        }
        compressionSession = nil
        if let converter = aacConverter {
            AudioConverterDispose(converter)
        }
        aacConverter = nil
        aacPrimed = false
    }

    // ---------------------------------------------------------------- video

    private func handleVideo(_ sampleBuffer: CMSampleBuffer) {
        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let width = Int32(CVPixelBufferGetWidth(imageBuffer))
        let height = Int32(CVPixelBufferGetHeight(imageBuffer))

        if compressionSession == nil || width != encodeWidth || height != encodeHeight {
            rebuildSession(width: width, height: height)
        }

        // Drop rather than queue when the encoder is behind. Buffering frames
        // in a 50 MB extension is how you get killed by the watchdog.
        if pendingFrames >= maxPendingFrames { return }
        pendingFrames += 1

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        frameIndex += 1

        let status = VTCompressionSessionEncodeFrame(
            compressionSession!,
            imageBuffer: imageBuffer,
            presentationTimeStamp: pts,
            duration: .invalid,
            frameProperties: nil,
            infoFlagsOut: nil
        ) { [weak self] status, _, sample in
            guard let self = self else { return }
            self.pendingFrames = max(0, self.pendingFrames - 1)
            guard status == noErr, let sample = sample else { return }
            self.emitEncoded(sample)
        }

        if status != noErr {
            pendingFrames = max(0, pendingFrames - 1)
            os_log("encode failed: %d", log: log, type: .error, status)
        }
    }

    private func rebuildSession(width: Int32, height: Int32) {
        if let old = compressionSession {
            VTCompressionSessionInvalidate(old)
        }
        compressionSession = nil

        var session: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: width,
            height: height,
            codecType: kCMVideoCodecType_H264,
            encoderSpecification: nil,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: nil,
            refcon: nil,
            compressionSessionOut: &session
        )
        guard status == noErr, let created = session else {
            os_log("VTCompressionSessionCreate failed: %d", log: log, type: .error, status)
            return
        }

        let props: [CFString: Any] = [
            kVTCompressionPropertyKey_RealTime: true,
            kVTCompressionPropertyKey_ProfileLevel: kVTProfileLevel_H264_High_AutoLevel,
            kVTCompressionPropertyKey_AllowFrameReordering: false,
            kVTCompressionPropertyKey_AverageBitRate: config.bitrate,
            kVTCompressionPropertyKey_ExpectedFrameRate: config.fps,
            kVTCompressionPropertyKey_MaxKeyFrameInterval: config.fps * 2,
            kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration: 2.0,
            kVTCompressionPropertyKey_H264EntropyMode: kVTH264EntropyMode_CABAC,
        ]
        for (key, value) in props {
            VTSessionSetProperty(created, key: key, value: value as CFTypeRef)
        }

        VTCompressionSessionPrepareToEncodeFrames(created)
        compressionSession = created
        encodeWidth = width
        encodeHeight = height

        os_log("encoder rebuilt at %dx%d", log: log, type: .info, width, height)
    }

    private func emitEncoded(_ sample: CMSampleBuffer) {
        guard let format = CMSampleBufferGetFormatDescription(sample),
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[CFString: Any]] else { return }

        let isKeyframe = !(attachments.first?[kCMSampleAttachmentKey_NotSync] as? Bool ?? false)

        if isKeyframe, let paramSets = parameterSets(from: format) {
            send(Frame(type: .videoConfig, ptsMs: nowMs(), payload: paramSets))
        }

        guard let block = CMSampleBufferGetDataBuffer(sample) else { return }
        var length = 0
        var pointer: UnsafeMutablePointer<Int8>?
        let status = CMBlockBufferGetDataPointer(
            block, atOffset: 0, lengthAtOffsetOut: nil,
            totalLengthOut: &length, dataPointerOut: &pointer
        )
        guard status == kCMBlockBufferNoErr, let base = pointer, length > 0 else { return }

        // Convert AVCC (length-prefixed) to Annex-B, which is what the PC
        // receiver's decoder expects and what the config message uses.
        let annexB = avccToAnnexB(base, length: length)
        send(Frame(type: .video, ptsMs: nowMs(), payload: annexB))
    }

    private func parameterSets(from format: CMFormatDescription) -> Data? {
        var out = Data()
        var count = 0
        CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
            format, parameterSetIndex: 0,
            parameterSetPointerOut: nil, parameterSetSizeOut: nil,
            parameterSetCountOut: &count, nalUnitHeaderLengthOut: nil
        )
        guard count > 0 else { return nil }

        for index in 0..<count {
            var pointer: UnsafePointer<UInt8>?
            var size = 0
            let status = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                format, parameterSetIndex: index,
                parameterSetPointerOut: &pointer, parameterSetSizeOut: &size,
                parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil
            )
            guard status == noErr, let p = pointer, size > 0 else { continue }
            out.append(contentsOf: [0, 0, 0, 1])
            out.append(p, count: size)
        }
        return out.isEmpty ? nil : out
    }

    private func avccToAnnexB(_ pointer: UnsafeMutablePointer<Int8>, length: Int) -> Data {
        var out = Data(capacity: length + 16)
        var offset = 0
        let bytes = UnsafeRawPointer(pointer).assumingMemoryBound(to: UInt8.self)

        while offset + 4 <= length {
            let nalLength = (Int(bytes[offset]) << 24) | (Int(bytes[offset + 1]) << 16)
                | (Int(bytes[offset + 2]) << 8) | Int(bytes[offset + 3])
            offset += 4
            guard nalLength > 0, offset + nalLength <= length else { break }
            out.append(contentsOf: [0, 0, 0, 1])
            out.append(bytes + offset, count: nalLength)
            offset += nalLength
        }
        return out
    }

    // ---------------------------------------------------------------- audio

    private func handleAudio(_ sampleBuffer: CMSampleBuffer) {
        guard let format = CMSampleBufferGetFormatDescription(sampleBuffer) else { return }

        // ReplayKit usually hands us AAC already. When it does, the frames go
        // straight out; re-encoding decoded AAC would cost CPU the extension
        // does not have.
        if isAlreadyAAC(format) {
            emitAACFrames(from: sampleBuffer)
            return
        }

        encodePCMToAAC(sampleBuffer, sourceFormat: format)
    }

    private func isAlreadyAAC(_ format: CMFormatDescription) -> Bool {
        guard let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(format) else {
            return false
        }
        return asbd.pointee.mFormatID == kAudioFormatMPEG4AAC
    }

    private func emitAACFrames(from sampleBuffer: CMSampleBuffer) {
        guard let format = CMSampleBufferGetFormatDescription(sampleBuffer) else { return }

        if !aacPrimed {
            if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(format) {
                // AudioSpecificConfig for AAC-LC: 5 bits object type (2),
                // 4 bits sample-rate index, 4 bits channel config.
                var config = Data(count: 2)
                let objectType: UInt8 = 2
                let freqIndex = sampleRateIndex(asbd.pointee.mSampleRate)
                let channels = UInt8(min(asbd.pointee.mChannelsPerFrame, 2))
                config[0] = (objectType << 3) | (freqIndex >> 1)
                config[1] = ((freqIndex & 1) << 7) | (channels << 3)
                send(Frame(type: .audioConfig, ptsMs: nowMs(), payload: config))
            }
            aacPrimed = true
        }

        // One read is enough: the first call in the previous draft passed nil
        // buffers, which does nothing but burn a syscall.
        guard CMSampleBufferGetNumSamples(sampleBuffer) > 0 else { return }

        var blockBuffer: CMBlockBuffer?
        var bufferList = AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(mNumberChannels: 0, mDataByteSize: 0, mData: nil)
        )
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: &bufferList,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr, let data = bufferList.mBuffers.mData else { return }

        let payload = Data(bytes: data, count: Int(bufferList.mBuffers.mDataByteSize))
        guard !payload.isEmpty else { return }
        send(Frame(type: .audio, ptsMs: nowMs(), payload: payload))
    }

    private func sampleRateIndex(_ rate: Double) -> UInt8 {
        let table: [Double] = [96000, 88200, 64000, 48000, 44100, 32000,
                               24000, 22050, 16000, 12000, 11025, 8000, 7350]
        if let index = table.firstIndex(where: { abs($0 - rate) < 1 }) {
            return UInt8(index)
        }
        return 4                                    // 44100 as the safe default
    }

    /// Converts PCM from ReplayKit into AAC-LC using AudioToolbox directly.
    private func encodePCMToAAC(_ sampleBuffer: CMSampleBuffer, sourceFormat: CMFormatDescription) {
        guard let sourceASBD = CMAudioFormatDescriptionGetStreamBasicDescription(sourceFormat)
        else { return }

        if aacConverter == nil {
            guard setUpAACConverter(source: sourceASBD.pointee) else { return }
        }
        guard let converter = aacConverter, let outASBD = aacStreamDescription else { return }

        var blockBuffer: CMBlockBuffer?
        var bufferList = AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(mNumberChannels: 0, mDataByteSize: 0, mData: nil)
        )
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer, bufferListSizeNeededOut: nil,
            bufferListOut: &bufferList,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr, let pcm = bufferList.mBuffers.mData else { return }

        let pcmBytes = Int(bufferList.mBuffers.mDataByteSize)
        let frames = pcmBytes / Int(sourceASBD.pointee.mBytesPerFrame)
        guard frames > 0 else { return }

        // Output buffer sized generously: AAC at these rates never exceeds it.
        let capacity = frames * 4 + 1024
        var output = [UInt8](repeating: 0, count: capacity)
        var packetSize = capacity
        var encodeStatus: OSStatus = -1
        var producedPackets: UInt32 = 0

        // `&output` would hand AudioToolbox a pointer to the Array struct,
        // not to its storage — the converter would then write over the array
        // header and corrupt the heap. withUnsafeMutableBytes gives the real
        // buffer and keeps it alive for the duration of the call.
        output.withUnsafeMutableBytes { rawOut in
            var outBuffer = AudioBuffer(
                mNumberChannels: outASBD.mChannelsPerFrame,
                mDataByteSize: UInt32(capacity),
                mData: rawOut.baseAddress
            )
            var outList = AudioBufferList(mNumberBuffers: 1, mBuffers: outBuffer)

            var inputBuffer = AudioBuffer(
                mNumberChannels: sourceASBD.pointee.mChannelsPerFrame,
                mDataByteSize: UInt32(pcmBytes),
                mData: UnsafeMutableRawPointer(mutating: pcm)
            )
            var inputList = AudioBufferList(mNumberBuffers: 1, mBuffers: inputBuffer)

            var ioOutputDataPackets = UInt32(1)

            encodeStatus = withUnsafeMutablePointer(to: &inputList) { inputPtr in
                withUnsafeMutablePointer(to: &outList) { outPtr in
                    AudioConverterFillComplexBuffer(
                        converter,
                        { _, ioPackets, outData, _ -> OSStatus in
                            guard ioPackets.pointee > 0 else { return noErr }
                            ioPackets.pointee = UInt32(frames)
                            outData.pointee = inputPtr.pointee
                            return noErr
                        },
                        nil,
                        &ioOutputDataPackets,
                        outPtr,
                        nil
                    )
                }
            }

            producedPackets = ioOutputDataPackets
            packetSize = Int(outList.mBuffers.mDataByteSize)
        }

        guard encodeStatus == noErr, producedPackets > 0 else { return }

        if !aacPrimed {
            emitAACConfig(from: outASBD)
            aacPrimed = true
        }

        let payload = Data(bytes: output, count: min(packetSize, capacity))
        send(Frame(type: .audio, ptsMs: nowMs(), payload: payload))
    }

    private func emitAACConfig(from asbd: AudioStreamBasicDescription) {
        let objectType: UInt8 = 2
        let freqIndex = sampleRateIndex(asbd.mSampleRate)
        let channels = UInt8(min(asbd.mChannelsPerFrame, 2))
        var config = Data(count: 2)
        config[0] = (objectType << 3) | (freqIndex >> 1)
        config[1] = ((freqIndex & 1) << 7) | (channels << 3)
        send(Frame(type: .audioConfig, ptsMs: nowMs(), payload: config))
    }

    private func setUpAACConverter(source: AudioStreamBasicDescription) -> Bool {
        var destination = AudioStreamBasicDescription(
            mSampleRate: source.mSampleRate,
            mFormatID: kAudioFormatMPEG4AAC,
            mFormatFlags: 0,
            mBytesPerPacket: 0,
            mFramesPerPacket: 1024,
            mBytesPerFrame: 0,
            mChannelsPerFrame: source.mChannelsPerFrame,
            mBitsPerChannel: 0,
            mReserved: 0
        )

        var converter: AudioConverterRef?
        let status = AudioConverterNew(&source, &destination, &converter)
        guard status == noErr, let created = converter else {
            os_log("AudioConverterNew failed: %d", log: log, type: .error, status)
            return false
        }

        var bitrate: UInt32 = 128_000
        AudioConverterSetProperty(
            created,
            kAudioConverterEncodeBitRate,
            UInt32(MemoryLayout<UInt32>.size),
            &bitrate
        )

        aacConverter = created
        aacStreamDescription = destination
        return true
    }
}
