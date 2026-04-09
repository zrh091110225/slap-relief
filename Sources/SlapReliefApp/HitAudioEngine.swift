import AVFAudio
import Foundation

final class HitAudioEngine {
    private let engine = AVAudioEngine()
    private let hitNode = AVAudioPlayerNode()
    private let comboNode = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    private var isStarted = false

    init() {
        engine.attach(hitNode)
        engine.attach(comboNode)
        engine.connect(hitNode, to: engine.mainMixerNode, format: format)
        engine.connect(comboNode, to: engine.mainMixerNode, format: format)
    }

    func setMasterVolume(_ volume: Double) {
        engine.mainMixerNode.outputVolume = Float(max(0, min(volume, 1)))
    }

    func play(hit event: HitEvent, volume: Double) {
        setMasterVolume(volume)
        ensureStarted()

        let impactBuffer = makeImpactBuffer(for: event)
        hitNode.scheduleBuffer(impactBuffer, at: nil, options: .interruptsAtLoop)
        if !hitNode.isPlaying {
            hitNode.play()
        }

        if event.comboTier > 0 {
            let comboBuffer = makeComboAccentBuffer(for: event)
            comboNode.scheduleBuffer(comboBuffer, at: nil, options: .interrupts)
            if !comboNode.isPlaying {
                comboNode.play()
            }
        }
    }

    private func ensureStarted() {
        guard !isStarted else { return }
        do {
            try engine.start()
            isStarted = true
        } catch {
            NSLog("HitAudioEngine start failed: \(error.localizedDescription)")
        }
    }

    private func makeImpactBuffer(for event: HitEvent) -> AVAudioPCMBuffer {
        let phase = event.phase
        let duration: Double
        let baseFrequency: Double
        let overtone: Double
        let shimmerFrequency: Double
        let bodyMix: Double
        let overtoneMix: Double
        let subMix: Double
        let shimmerMix: Double
        let clickPeak: Double
        let crackPeak: Double
        let attackDuration: Double
        let decayStrength: Double

        switch phase {
        case .confirmation:
            duration = 0.10 + Double(event.finalTier) * 0.012
            baseFrequency = 132.0 + Double(event.finalTier) * 20.0
            overtone = 320.0 + Double(event.finalTier) * 28.0
            shimmerFrequency = 760.0 + Double(event.finalTier) * 54.0
            bodyMix = 0.18
            overtoneMix = 0.22
            subMix = 0.0
            shimmerMix = 0.05
            clickPeak = 0.34
            crackPeak = 0.0
            attackDuration = 0.010
            decayStrength = 8.8
        case .impact:
            duration = 0.18 + Double(event.finalTier - 2) * 0.022
            baseFrequency = 104.0 + Double(event.finalTier) * 22.0
            overtone = 220.0 + Double(event.finalTier) * 32.0
            shimmerFrequency = 660.0 + Double(event.finalTier) * 44.0
            bodyMix = 0.38
            overtoneMix = 0.24
            subMix = 0.10
            shimmerMix = 0.08
            clickPeak = 0.28
            crackPeak = 0.04
            attackDuration = 0.014
            decayStrength = 7.2
        case .burst:
            duration = 0.26 + Double(event.finalTier - 4) * 0.032 + Double(event.comboTier) * 0.012
            baseFrequency = 88.0 + Double(event.finalTier) * 20.0
            overtone = 176.0 + Double(event.finalTier) * 34.0
            shimmerFrequency = 620.0 + Double(event.finalTier) * 48.0
            bodyMix = 0.52
            overtoneMix = 0.28
            subMix = 0.18
            shimmerMix = 0.12
            clickPeak = 0.34
            crackPeak = 0.14
            attackDuration = 0.016
            decayStrength = 6.1
        case .finisher:
            duration = 0.34 + Double(event.comboTier) * 0.02
            baseFrequency = 72.0 + Double(event.finalTier) * 18.0
            overtone = 160.0 + Double(event.finalTier) * 30.0
            shimmerFrequency = 700.0 + Double(event.finalTier) * 44.0
            bodyMix = 0.58
            overtoneMix = 0.30
            subMix = 0.26
            shimmerMix = 0.16
            clickPeak = 0.42
            crackPeak = 0.24
            attackDuration = 0.010
            decayStrength = 5.6
        }

        let frameCount = AVAudioFrameCount(format.sampleRate * duration)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount

        let channels = UnsafeBufferPointer(start: buffer.floatChannelData, count: Int(format.channelCount))
        let tier = Double(event.finalTier)
        let amplitudeGain = min(max(event.amplitude * 1.6, 0.2), 1.0)

        for frame in 0..<Int(frameCount) {
            let t = Double(frame) / format.sampleRate
            let attack = min(t / attackDuration, 1)
            let decay = exp(-decayStrength * t / duration)
            let envelope = attack * decay
            let rumble = sin(2 * .pi * baseFrequency * t)
            let body = bodyMix * rumble + overtoneMix * sin(2 * .pi * overtone * t)
            let sub = subMix * sin(2 * .pi * (baseFrequency * 0.52) * t)
            let shimmerEnvelope = exp(-(phase == .confirmation ? 12.0 : phase == .finisher ? 20.0 : 16.0) * t / duration)
            let shimmer = shimmerMix * sin(2 * .pi * shimmerFrequency * t) * shimmerEnvelope
            let clickFrames = phase == .finisher ? 560.0 : phase == .burst ? 520.0 : phase == .impact ? 420.0 : 260.0
            let click = frame < Int(clickFrames)
                ? (1 - Double(frame) / clickFrames) * clickPeak
                : 0
            let crack = crackPeak > 0 && frame < 240
                ? sin(2 * .pi * (1_180.0 + tier * 92.0) * t) * (1 - Double(frame) / 240.0) * crackPeak
                : 0
            let sample = Float((body * envelope + sub * envelope + shimmer + click + crack) * amplitudeGain)

            channels[0][frame] = sample
            channels[1][frame] = sample
        }

        return buffer
    }

    private func makeComboAccentBuffer(for event: HitEvent) -> AVAudioPCMBuffer {
        let phase = event.phase
        let duration: Double
        let startFrequency: Double
        let endFrequency: Double
        let shimmerGain: Double
        let amplitude: Double

        switch phase {
        case .confirmation:
            duration = 0.10
            startFrequency = 520.0
            endFrequency = 660.0
            shimmerGain = 0
            amplitude = 0.10
        case .impact:
            duration = 0.13
            startFrequency = event.comboTier == 1 ? 560.0 : 700.0
            endFrequency = event.comboTier == 1 ? 760.0 : 940.0
            shimmerGain = 0.03
            amplitude = 0.14
        case .burst:
            duration = event.comboTier >= 2 ? 0.18 : 0.14
            startFrequency = event.comboTier == 1 ? 600.0 : 760.0
            endFrequency = event.comboTier == 1 ? 840.0 : 1_080.0
            shimmerGain = 0.06
            amplitude = 0.17
        case .finisher:
            duration = 0.20
            startFrequency = 720.0
            endFrequency = 1_180.0
            shimmerGain = 0.09
            amplitude = 0.20
        }

        let frameCount = AVAudioFrameCount(format.sampleRate * duration)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount

        let channels = UnsafeBufferPointer(start: buffer.floatChannelData, count: Int(format.channelCount))

        for frame in 0..<Int(frameCount) {
            let t = Double(frame) / format.sampleRate
            let progress = t / duration
            let envelope = exp(-(phase == .finisher ? 7.2 : event.comboTier >= 2 ? 8.0 : 10.0) * progress)
            let frequency = startFrequency + (endFrequency - startFrequency) * progress
            let shimmer = shimmerGain * sin(2 * .pi * (frequency * 1.6) * t)
            let sample = Float((sin(2 * .pi * frequency * t) * amplitude + shimmer) * envelope)
            channels[0][frame] = sample
            channels[1][frame] = sample
        }

        return buffer
    }
}
