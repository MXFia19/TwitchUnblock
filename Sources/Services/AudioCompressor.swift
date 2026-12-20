import AVFoundation
import MediaToolbox

// ═══════════════════════════════════════════════════════════════════════════
//  Compresseur audio (Réglages → Lecteur), comme sur le site et Android :
//  le DynamicsCompressorNode réglé comme FrankerFaceZ (seuil −50 dB, genou
//  40 dB, rapport 12, attaque immédiate, relâche 0,25 s, rattrapage
//  automatique de +16,5 dB). Les pics de son sont rabotés, les passages
//  calmes remontés. Anticipation de 5 ms (la baisse de gain arrive avant
//  l'attaque d'un son fort), même gain pour tous les canaux.
//
//  Branché par un MTAudioProcessingTap sur le mélange de l'élément (piste
//  spéciale `mixID`) : Apple ne le permet sur du HLS qu'à partir d'iOS 27
//  (« What's new in HLS », WWDC 2026), FairPlay excepté. Avant, le réglage
//  est caché. Pas sur Mac non plus : la version Mac est construite avec un
//  SDK plus ancien. En AirPlay vidéo, c'est le récepteur qui lit le flux :
//  pas de compresseur. Fichier propre à l'iPhone (pas dans l'app Apple TV,
//  où tvOS a son propre « Réduire les sons forts »).
// ═══════════════════════════════════════════════════════════════════════════

enum AudioCompressor {
    static let key = "cfg_audio_compressor"

    /// Lu par le fil audio (CompressorTapState.process) ; posé par
    /// AppStore.audioCompressor. Coupé, un compresseur déjà posé ramène son
    /// gain à 0 dB : le son passe tel quel, sans coupure.
    static var enabled = false

    /// Réglage proposé : iOS 27 et plus, pas sur Mac.
    static var isSupported: Bool {
        #if targetEnvironment(macCatalyst)
        return false
        #else
        if #available(iOS 27, *) { return true }
        return false
        #endif
    }

    /// À appliquer avant la lecture (VodUnmuteLoader.playerItem), réglage
    /// allumé seulement : allumé en cours de lecture, les lecteurs recréent
    /// leur élément (.tuSpatialAudioChanged).
    static func apply(to item: AVPlayerItem) {
        #if !targetEnvironment(macCatalyst)
        guard #available(iOS 27, *), enabled else { return }
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: nil,
            init: { _, _, storageOut in
                storageOut.pointee = Unmanaged.passRetained(CompressorTapState()).toOpaque()
            },
            finalize: { tap in
                Unmanaged<CompressorTapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, format in
                CompressorTapState.of(tap).prepare(format.pointee)
            },
            unprepare: { tap in
                CompressorTapState.of(tap).unprepare()
            },
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
                CompressorTapState.of(tap).process(buffers, frames: Int(framesOut.pointee))
            })
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
                                                kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        guard status == noErr, let tap else {
            logger.warn("AUDIO", "Compresseur audio indisponible", "MTAudioProcessingTapCreate \(status)")
            return
        }
        let params = AVMutableAudioMixInputParameters()
        params.trackID = AVAudioMixInputParametersTrackID.mixID.rawValue
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        item.audioMix = mix
        #endif
    }
}

// Pas sur Mac : le réglage n'y est pas proposé (isSupported), et le pont
// vers les tampons audio n'y existe pas.
#if !targetEnvironment(macCatalyst)
/// État d'un compresseur posé sur un élément. `process` tourne sur le fil
/// audio, en temps réel : aucune allocation ni verrou, tampons préparés par
/// `prepare`. PCM flottant 32 bits (format par défaut d'un tap), entrelacé
/// ou non ; tout autre format passe sans lui.
private final class CompressorTapState {
    /// Format géré.
    private var ok = false
    private var interleaved = false
    private var channels = 0
    /// Gain appliqué (dB, rattrapage compris), lissé.
    private var gainDb: Float = 0
    private var attack: Float = 0
    private var release: Float = 0
    /// Ligne à retard de 5 ms, `delayFrames` × `channels` échantillons.
    private var delay: UnsafeMutablePointer<Float>?
    private var delayFrames = 1
    private var delayPos = 0
    /// Compresseur en marche (ligne à retard comprise) depuis la préparation.
    private var running = false

    static func of(_ tap: MTAudioProcessingTap) -> CompressorTapState {
        Unmanaged<CompressorTapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    }

    func prepare(_ f: AudioStreamBasicDescription) {
        unprepare()
        channels = Int(max(1, f.mChannelsPerFrame))
        interleaved = f.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        ok = f.mFormatID == kAudioFormatLinearPCM && f.mFormatFlags & kAudioFormatFlagIsFloat != 0
            && f.mBitsPerChannel == 32
        let rate: Float = f.mSampleRate > 0 ? Float(f.mSampleRate) : 48_000
        attack = expf(-1 / (0.001 * rate))
        release = expf(-1 / (0.25 * rate))
        delayFrames = max(1, Int(0.005 * rate))
        let d = UnsafeMutablePointer<Float>.allocate(capacity: delayFrames * channels)
        d.initialize(repeating: 0, count: delayFrames * channels)
        delay = d
        delayPos = 0
        gainDb = 0
        running = false
    }

    func unprepare() {
        delay?.deallocate()
        delay = nil
        ok = false
    }

    deinit { delay?.deallocate() }

    func process(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        guard ok, let delay, frames > 0 else { return }
        let on = AudioCompressor.enabled
        // Mis en marche : la ligne à retard repart de zéro (5 ms de silence).
        // Coupé, il reste en marche en ramenant son gain à 0 dB : pas de son sauté.
        if on && !running {
            running = true
            delay.update(repeating: 0, count: delayFrames * channels)
            delayPos = 0
            gainDb = 0
        }
        guard running else { return }
        let abl = UnsafeMutableAudioBufferListPointer(list)
        let n = channels
        let bytes = frames * MemoryLayout<Float>.size
        // Entrelacé : un tampon de n canaux ; sinon un tampon par canal.
        if interleaved {
            guard abl.count >= 1, Int(abl[0].mNumberChannels) == n, abl[0].mData != nil,
                  Int(abl[0].mDataByteSize) >= bytes * n else { return }
        } else {
            guard abl.count >= n else { return }
            for c in 0..<n where abl[c].mData == nil || Int(abl[c].mDataByteSize) < bytes { return }
        }
        let stride = interleaved ? n : 1
        func channel(_ c: Int) -> UnsafeMutablePointer<Float> {
            interleaved
                ? abl[0].mData!.assumingMemoryBound(to: Float.self) + c
                : abl[c].mData!.assumingMemoryBound(to: Float.self)
        }
        for i in 0..<frames {
            let at = i * stride
            var peak: Float = 0
            for c in 0..<n {
                let a = abs(channel(c)[at])
                if a > peak { peak = a }
            }
            let target = on ? Self.targetGain(peak) : 0
            gainDb = target < gainDb ? target + (gainDb - target) * attack
                                     : target + (gainDb - target) * release
            let g: Float = abs(gainDb) < 0.01 ? 1 : powf(10, gainDb / 20)
            let base = delayPos * n
            for c in 0..<n {
                let p = channel(c) + at
                let s = p.pointee
                p.pointee = min(1, max(-1, delay[base + c] * g))
                delay[base + c] = s
            }
            delayPos = delayPos + 1 == delayFrames ? 0 : delayPos + 1
        }
    }

    /// Niveau de sortie (dB) d'un niveau d'entrée : 1:1 sous le seuil (−50),
    /// genou progressif sur 40 dB au-dessus, puis 1:12.
    private static func curve(_ x: Float) -> Float {
        let threshold: Float = -50, knee: Float = 40, ratio: Float = 12
        if x <= threshold { return x }
        if x < threshold + knee {
            return x + (1 / ratio - 1) * (x - threshold) * (x - threshold) / (2 * knee)
        }
        return threshold + knee / 2 + knee / (2 * ratio) + (x - threshold - knee) / ratio
    }

    /// Gain voulu (dB) pour un niveau crête (0 à 1). Rattrapage automatique
    /// du DynamicsCompressorNode : −0,6 × curve(0) = +16,5 dB.
    private static func targetGain(_ peak: Float) -> Float {
        let x: Float = peak > 1e-6 ? 20 * log10f(peak) : -120
        return curve(x) - x + 16.5
    }
}
#endif
