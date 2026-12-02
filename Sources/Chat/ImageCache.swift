import UIKit
import ImageIO
import CryptoKit

// MARK: – Image décodée (statique ou animée)
/// Une seule frame ⇒ statique. Plusieurs ⇒ emote animée (GIF / WebP animé / APNG).
final class CachedImage {
    let frames: [UIImage]
    let duration: TimeInterval     // durée totale de l'animation (0 si statique)
    let bytes: Int
    /// Emote trop lourde pour être décodée d'avance : `frames` n'a que la
    /// première image, la suite est jouée depuis le fichier.
    let stream: EmoteStream?
    init(frames: [UIImage], duration: TimeInterval, bytes: Int, stream: EmoteStream? = nil) {
        self.frames = frames; self.duration = duration; self.bytes = bytes; self.stream = stream
    }
    var isAnimated: Bool { frames.count > 1 || stream != nil }
    var first: UIImage? { frames.first }
    /// Ratio largeur/hauteur, borné pour éviter les emotes délirantes.
    var aspect: CGFloat {
        guard let s = first?.size, s.height > 0 else { return 1 }
        return min(4, max(0.25, s.width / s.height))
    }
}

// MARK: – Emote longue, jouée depuis le fichier
/// ImageIO décode chaque frame au moment de l'afficher et respecte ses
/// délais. Un seul lecteur par emote, partagé par toutes les vues qui la
/// montrent ; il s'arrête quand il n'en reste plus. File principale seulement.
final class EmoteStream {
    private let data: Data
    private let views = NSHashTable<UIImageView>.weakObjects()
    private var running = false
    init(_ data: Data) { self.data = data }

    func add(_ view: UIImageView) {
        views.add(view)
        guard !running else { return }
        let forever: [CFString: Any] = [kCGImageAnimationLoopCount: kCFNumberPositiveInfinity as Any]
        running = CGAnimateImageDataWithBlock(data as CFData, forever as CFDictionary) { [weak self] _, frame, stop in
            guard let self, self.views.anyObject != nil else {
                stop.pointee = true
                self?.running = false
                return
            }
            let image = UIImage(cgImage: frame)
            for view in self.views.allObjects { view.image = image }
        } == noErr
    }

    func remove(_ view: UIImageView) { views.remove(view) }
}

// MARK: – Cache d'images emotes / badges (mémoire + disque)
//
// Objectif : zéro temps de chargement quand le chat défile vite. Une emote déjà
// vue est lue **en mémoire de façon synchrone** (pas d'AsyncImage, pas de clignotement).
// Le disque évite de re-télécharger dans la session, et vit dans Caches/ (donc
// iOS peut le récupérer tout seul sous pression de stockage).
final class ImageCache {
    static let shared = ImageCache()

    private let memory = NSCache<NSString, CachedImage>()
    private let dir: URL
    private let fm = FileManager.default
    private let lock = NSLock()
    private var inFlight: [String: Task<CachedImage?, Never>] = [:]
    /// Chats ouverts (lecteur, multi-live) : la purge automatique attend la
    /// fermeture du dernier. Fermer un chat du multi-live vidait aussi les
    /// images des autres, retéléchargées aussitôt.
    private var openChats = 0

    private init() {
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        dir = caches.appendingPathComponent("emote-cache", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        memory.totalCostLimit = 48 * 1024 * 1024   // ~48 Mo décodés en RAM
    }

    // MARK: Lecture rapide (synchrone, mémoire uniquement)
    func cached(_ url: String) -> CachedImage? { memory.object(forKey: url as NSString) }

    // MARK: Chargement (mémoire → disque → réseau)
    func image(for url: String) async -> CachedImage? {
        if let hit = cached(url) { return hit }

        // Dédoublonne les demandes concurrentes sur la même URL (chat qui spamme
        // la même emote ⇒ un seul téléchargement/décodage).
        lock.lock()
        // En échec il y a moins de 5 min : pas redemandée à chaque message
        // (une emote morte repartait sur le réseau à chaque ligne du chat).
        if let failed = failedAt[url], Date().timeIntervalSince(failed) < 300 { lock.unlock(); return nil }
        if let running = inFlight[url] { lock.unlock(); return await running.value }
        let task = Task<CachedImage?, Never>.detached(priority: .userInitiated) { [weak self] in
            await self?.load(url) ?? nil
        }
        inFlight[url] = task
        lock.unlock()

        let result = await task.value
        lock.lock()
        inFlight[url] = nil
        if result == nil {
            if failedAt.count > 500 {
                let now = Date()
                failedAt = failedAt.filter { now.timeIntervalSince($0.value) < 300 }
            }
            failedAt[url] = Date()
        } else {
            failedAt[url] = nil
        }
        lock.unlock()
        return result
    }

    /// Adresses en échec récent (voir image(for:)).
    private var failedAt: [String: Date] = [:]

    private func load(_ url: String) async -> CachedImage? {
        let file = dir.appendingPathComponent(Self.key(url))

        // 1) Disque
        if let data = try? Data(contentsOf: file), let img = Self.decode(data) {
            memory.setObject(img, forKey: url as NSString, cost: img.bytes)
            return img
        }

        // 2) Réseau (ou fichier gardé avec une VOD téléchargée : file://)
        // 15 s au plus (60 par défaut) : une adresse muette ne tient pas la file.
        guard let u = URL(string: url),
              let (data, resp) = try? await URLSession.shared.tracedData(for: URLRequest(url: u, timeoutInterval: 15)),
              (resp as? HTTPURLResponse)?.statusCode == 200 || u.isFileURL,
              let img = Self.decode(data) else { return nil }

        if !u.isFileURL { try? data.write(to: file, options: .atomic) }
        memory.setObject(img, forKey: url as NSString, cost: img.bytes)
        return img
    }

    /// Côté le plus long au-delà duquel une image est réduite au décodage :
    /// les emotes (128 px au plus) n'y sont pas touchées ; un GIF de GIPHY
    /// (480 px et plus, des dizaines d'images) prenait sinon des dizaines de Mo.
    private static let maxSide = 256

    // MARK: Décodage (gère GIF / WebP animé / APNG via ImageIO)
    // Chaque image à son délai, les emotes longues jouées depuis le fichier
    // (PR #13 d'ihavenoface).
    private static func decode(_ data: Data) -> CachedImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(src)
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let side = max((props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0,
                       (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0)
        let big = side > maxSide
        let thumb: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                      kCGImageSourceCreateThumbnailWithTransform: true,
                                      kCGImageSourceThumbnailMaxPixelSize: maxSide]
        func frame(_ i: Int) -> CGImage? {
            big ? CGImageSourceCreateThumbnailAtIndex(src, i, thumb as CFDictionary)
                : CGImageSourceCreateImageAtIndex(src, i, nil)
        }

        // Coût en mémoire : les images décodées (largeur × hauteur × 4), pas le
        // fichier compressé — une emote 7TV animée de 150 Ko en pèse ~4,5 Mo, et
        // le plafond de 48 Mo laissait monter le cache à des centaines de Mo.
        func cost(_ cg: CGImage) -> Int { cg.bytesPerRow * cg.height }

        if count <= 1 {
            guard let cg = frame(0) else { return nil }
            return CachedImage(frames: [UIImage(cgImage: cg)], duration: 0, bytes: max(1, cost(cg)))
        }

        // Trop lourde une fois décodée (570 frames de 86 px : 12 Mo) : jouée
        // depuis le fichier. Avant, on en jetait jusqu'à six frames sur sept
        // et elle passait en diaporama.
        guard let firstFrame = frame(0) else { return nil }
        if cost(firstFrame) * count > 4 * 1024 * 1024 {
            return CachedImage(frames: [UIImage(cgImage: firstFrame)], duration: 0,
                               bytes: data.count + cost(firstFrame), stream: EmoteStream(data))
        }

        var kept: [UIImage] = []
        var delays: [Int] = []   // centièmes de seconde
        var bytes = 0
        for i in 0..<count {
            guard let cg = frame(i) else { continue }
            kept.append(UIImage(cgImage: cg))
            bytes += cost(cg)
            delays.append(max(1, Int((delay(src, i) * 100).rounded())))
        }
        guard !kept.isEmpty else { return nil }
        if kept.count == 1 { return CachedImage(frames: kept, duration: 0, bytes: max(1, bytes)) }
        let frames = zip(kept, repeats(delays)).flatMap { Array(repeating: $0, count: $1) }
        return CachedImage(frames: frames, duration: Double(delays.reduce(0, +)) / 100, bytes: max(1, bytes))
    }

    /// UIImageView joue ses images à cadence fixe, or les délais d'une emote
    /// varient (image tenue, puis rafale) : chaque frame est répétée selon
    /// son délai (centièmes), au pas de leur PGCD — grossi au besoin pour
    /// rester sous 600 entrées (des références, pas des copies).
    static func repeats(_ delays: [Int]) -> [Int] {
        func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
        var tick = max(1, delays.reduce(0, gcd))
        while delays.reduce(0, +) / tick > 600 { tick *= 2 }
        return delays.map { max(1, Int((Double($0) / Double(tick)).rounded())) }
    }

    private static func delay(_ src: CGImageSource, _ index: Int) -> TimeInterval {
        guard let props = CGImageSourceCopyPropertiesAtIndex(src, index, nil) as? [CFString: Any]
        else { return 0.1 }
        let candidates: [(CFString, CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary,   kCGImagePropertyGIFUnclampedDelayTime,   kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyWebPDictionary,  kCGImagePropertyWebPUnclampedDelayTime,  kCGImagePropertyWebPDelayTime),
            (kCGImagePropertyPNGDictionary,   kCGImagePropertyAPNGUnclampedDelayTime,  kCGImagePropertyAPNGDelayTime),
            (kCGImagePropertyHEICSDictionary, kCGImagePropertyHEICSUnclampedDelayTime, kCGImagePropertyHEICSDelayTime)
        ]
        for (dict, unclamped, clamped) in candidates {
            guard let d = props[dict] as? [CFString: Any] else { continue }
            // 10 ms ou moins : 100 ms, comme les navigateurs et Chatterino
            // (sinon ces emotes défilaient dix fois trop vite).
            if let v = d[unclamped] as? Double, v > 0.001 { return v < 0.011 ? 0.1 : v }
            if let v = d[clamped]   as? Double, v > 0.001 { return v }
        }
        return 0.1
    }

    private static func key(_ url: String) -> String {
        let digest = SHA256.hash(data: Data(url.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Entretien
    /// Taille occupée sur le disque (octets).
    func diskSize() -> Int64 {
        guard let items = try? fm.contentsOfDirectory(at: dir,
                includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles])
        else { return 0 }
        return items.reduce(0) { acc, f in
            acc + Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    func fileCount() -> Int {
        (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil,
                                     options: [.skipsHiddenFiles]))?.count ?? 0
    }

    func chatOpened() { lock.lock(); openChats += 1; lock.unlock() }
    func chatClosed() { lock.lock(); openChats = max(0, openChats - 1); lock.unlock() }
    private var otherChatsOpen: Bool { lock.lock(); defer { lock.unlock() }; return openChats > 1 }

    /// Vide tout (mémoire + disque). Le disque en arrière-plan : des milliers
    /// de fichiers effacés sur la file principale figeaient l'interface.
    /// `done` : sur la file principale, une fois le disque vidé.
    func purge(done: (() -> Void)? = nil) {
        memory.removeAllObjects()
        let dir = self.dir, fm = self.fm
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let freed = self?.diskSize() ?? 0
            // Les fichiers, pas le dossier : une image écrite pendant ce
            // temps ne tombe pas dans un dossier absent.
            let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for f in files { try? fm.removeItem(at: f) }
            logger.info("CACHE", "Cache images vidé", ByteCountFormatter.string(fromByteCount: freed, countStyle: .file))
            if let done { DispatchQueue.main.async { done() } }
        }
    }

    /// « Recharger les emotes » d'un chat : sans toucher aux images des
    /// autres chats ouverts (multi-live).
    func purgeUnlessShared() {
        guard !otherChatsOpen else { return }
        purge()
    }

    /// Vide seulement si l'utilisateur a activé la purge automatique
    /// (réglages), et quand plus aucun chat n'est ouvert.
    func purgeIfNeeded() {
        let auto = UserDefaults.standard.object(forKey: "cfg_purge_cache") as? Bool ?? true
        guard auto else { return }
        lock.lock(); let open = openChats; lock.unlock()
        guard open == 0 else { return }
        purge()
    }
}
