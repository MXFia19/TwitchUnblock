import Foundation
import Combine

// MARK: – Cache des métadonnées de VOD (durée + nombre de vues)
//
// L'historique ne stocke que l'id, le titre et la miniature. Pour afficher
// « où on en est / durée totale » et le nombre de vues, on complète à la
// demande : chaque ligne visible déclenche une récupération, mise en cache
// pour la session (une seule requête par VOD, même si la ligne réapparaît).
//
// Gardées aussi entre deux lancements (200 au plus, relues après 12 h) :
// « Continuer à regarder » redemandait sinon la durée de chaque VOD de
// l'historique à chaque ouverture de l'app.
@MainActor
final class VodMetaStore: ObservableObject {
    static let shared = VodMetaStore()
    private init() {
        guard let data = UserDefaults.standard.data(forKey: Self.diskKey),
              let saved = try? JSONDecoder().decode([String: Saved].self, from: data) else { return }
        let now = Date().timeIntervalSince1970
        for (id, s) in saved where now - s.at < 7 * 86_400 {
            metas[id] = VodMeta(title: s.title, streamer: s.streamer, thumb: s.thumb,
                                lengthSeconds: s.length, viewCount: s.views, login: s.login)
            fetchedAt[id] = Date(timeIntervalSince1970: s.at)
        }
    }

    private struct Saved: Codable {
        let title: String, streamer: String, thumb: String
        let length: Int, views: Int, login: String
        let at: Double
    }
    private static let diskKey = "vod_meta_cache"
    /// Dernière réponse de Twitch, par VOD : au-delà de 12 h, relue (VOD
    /// d'un live encore en cours, qui s'allonge).
    private var fetchedAt: [String: Date] = [:]
    private var saveTask: Task<Void, Never>?

    @Published private(set) var metas: [String: VodMeta] = [:]
    private var inFlight = Set<String>()
    /// VODs restées sans réponse, connexion présente (supprimée, expirée) :
    /// pas redemandées avant 5 min. « Continuer à regarder » parcourt tout
    /// l'historique à chaque retour sur l'Accueil : chacune y coûtait une
    /// requête à chaque fois.
    private var failedAt: [String: Date] = [:]

    func meta(_ id: String) -> VodMeta? { metas[id] }

    func load(_ id: String) async {
        guard !id.isEmpty, !inFlight.contains(id) else { return }
        if metas[id] != nil,
           Date().timeIntervalSince(fetchedAt[id] ?? .distantPast) < 12 * 3600 { return }
        if let failed = failedAt[id], Date().timeIntervalSince(failed) < 300 { return }
        inFlight.insert(id)
        let m = await getVodMetaGQL(id)
        inFlight.remove(id)
        if let m = m {
            metas[id] = m
            fetchedAt[id] = Date()
            scheduleSave()
        } else if !Task.isCancelled, NetworkStatus.shared.isOnline {
            // Requête annulée (ligne sortie de l'écran) ou hors ligne : pas
            // un échec de la VOD, elle sera redemandée.
            failedAt[id] = Date()
        }
    }

    /// Écrit un instant après la dernière réponse : un parcours de
    /// l'historique ne réécrit pas le cache à chaque VOD.
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, let self else { return }
            let recent = self.fetchedAt.sorted { $0.value > $1.value }.prefix(200)
            var out: [String: Saved] = [:]
            for (id, at) in recent {
                guard let m = self.metas[id] else { continue }
                out[id] = Saved(title: m.title, streamer: m.streamer, thumb: m.thumb,
                                length: m.lengthSeconds, views: m.viewCount, login: m.login,
                                at: at.timeIntervalSince1970)
            }
            if let data = try? JSONEncoder().encode(out) {
                UserDefaults.standard.set(data, forKey: Self.diskKey)
            }
        }
    }
}
