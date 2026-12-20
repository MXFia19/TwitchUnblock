import MetricKit
import UIKit

// ═══════════════════════════════════════════════════════════════════════════
//  Fermetures en arrière-plan (fb_mxtgzor5 : « l'app se ferme une minute
//  après le verrouillage »). Le journal ne repère un arrêt brutal que si l'app
//  était au premier plan (AppLogger, log_in_foreground) : tuée en arrière-plan,
//  elle ne laissait aucune trace.
//
//  1. Marqueur : passée en arrière-plan alors qu'un lecteur tenait la session
//     audio, l'app note l'heure, puis toutes les 15 s qu'elle tourne encore.
//     Revenue au premier plan ou fermée normalement, le marqueur s'efface.
//     Encore là au lancement suivant : erreur au journal, avec le temps passé
//     en arrière-plan et le dernier signe de vie. Un dernier signe de vie
//     bien avant la fermeture : iOS avait d'abord suspendu l'app (son arrêté).
//  2. MetricKit : la raison donnée par iOS. Plantages et excès de processeur
//     arrivent au lancement suivant (iOS 15 et plus) ; le décompte des
//     fermetures en arrière-plan par cause (processeur, mémoire, chien de
//     garde…), une fois par jour. iOS ne les envoie que si l'appareil
//     partage ses analyses avec les développeurs : ils peuvent ne jamais venir.
//
//  Fichier propre à l'iPhone (MetricKit n'existe pas sur l'Apple TV).
// ═══════════════════════════════════════════════════════════════════════════

final class ExitDiagnostics: NSObject, MXMetricManagerSubscriber {
    static let shared = ExitDiagnostics()

    /// Heure du passage en arrière-plan (lecteur ouvert), et dernier signe de vie.
    private static let sinceKey = "exit_bg_playback_since"
    private static let aliveKey = "exit_bg_playback_alive"
    private var timer: Timer?

    func start() {
        reportPreviousSession()
        MXMetricManager.shared.add(self)
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.enteredBackground()
        }
        nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.clear()
        }
        nc.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.clear()
        }
    }

    // MARK: – Marqueur

    private func reportPreviousSession() {
        let ud = UserDefaults.standard
        let since = ud.double(forKey: Self.sinceKey)
        guard since > 0 else { return }
        let alive = max(ud.double(forKey: Self.aliveKey), since)
        ud.removeObject(forKey: Self.sinceKey)
        ud.removeObject(forKey: Self.aliveKey)
        let date = Date(timeIntervalSince1970: since)
        let clock = DateFormatter.localizedString(from: date, dateStyle: .short, timeStyle: .medium)
        logger.error("APP", "App fermée en arrière-plan pendant la lecture (session précédente)",
                     "passée en arrière-plan le \(clock) · encore en vie \(Int(alive - since)) s après"
                     + " · rien noté depuis : fermée par iOS (ou balayée dans le sélecteur d'apps)")
    }

    private func enteredBackground() {
        guard PlaybackAudio.shared.hasOwners else { return }
        let now = Date().timeIntervalSince1970
        UserDefaults.standard.set(now, forKey: Self.sinceKey)
        UserDefaults.standard.set(now, forKey: Self.aliveKey)
        timer?.invalidate()
        // Ne tourne que tant que l'app tourne : suspendue, elle s'arrête, et
        // le dernier signe de vie le dit.
        let t = Timer(timeInterval: 15, repeats: true) { _ in
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.aliveKey)
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func clear() {
        timer?.invalidate()
        timer = nil
        UserDefaults.standard.removeObject(forKey: Self.sinceKey)
        UserDefaults.standard.removeObject(forKey: Self.aliveKey)
    }

    // MARK: – MetricKit (appelé sur une file quelconque)

    /// Décompte quotidien des fermetures en arrière-plan, par cause.
    func didReceive(_ payloads: [MXMetricPayload]) {
        for payload in payloads {
            guard let bg = payload.applicationExitMetrics?.backgroundExitData else { continue }
            let serious: [(String, Int)] = [
                ("processeur", bg.cumulativeCPUResourceLimitExitCount),
                ("limite de mémoire", bg.cumulativeMemoryResourceLimitExitCount),
                ("chien de garde", bg.cumulativeAppWatchdogExitCount),
                ("tâche d'arrière-plan trop longue", bg.cumulativeBackgroundTaskAssertionTimeoutExitCount),
                ("fichier verrouillé", bg.cumulativeSuspendedWithLockedFileExitCount),
                ("accès mémoire", bg.cumulativeBadAccessExitCount),
                ("instruction illégale", bg.cumulativeIllegalInstructionExitCount),
                ("anormale", bg.cumulativeAbnormalExitCount),
            ].filter { $0.1 > 0 }
            let usual: [(String, Int)] = [
                ("normale", bg.cumulativeNormalAppExitCount),
                ("pression mémoire", bg.cumulativeMemoryPressureExitCount),
            ].filter { $0.1 > 0 }
            guard !serious.isEmpty || !usual.isEmpty else { continue }
            let period = DateFormatter.localizedString(from: payload.timeStampBegin, dateStyle: .short, timeStyle: .short)
                + " → " + DateFormatter.localizedString(from: payload.timeStampEnd, dateStyle: .short, timeStyle: .short)
            let detail = (serious + usual).map { "\($0.0) \($0.1)" }.joined(separator: " · ") + " · \(period)"
            DispatchQueue.main.async {
                if serious.isEmpty {
                    logger.info("APP", "Fermetures en arrière-plan relevées par iOS", detail)
                } else {
                    logger.error("APP", "Fermetures en arrière-plan relevées par iOS", detail)
                }
            }
        }
    }

    /// Plantages et excès de processeur, au lancement suivant (iOS 15 et plus).
    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            for cpu in payload.cpuExceptionDiagnostics ?? [] {
                let used = Int(cpu.totalCPUTime.converted(to: .seconds).value)
                let over = Int(cpu.totalSampledTime.converted(to: .seconds).value)
                DispatchQueue.main.async {
                    logger.error("APP", "Trop de processeur relevé par iOS", "\(used) s de processeur en \(over) s")
                }
            }
            for crash in payload.crashDiagnostics ?? [] {
                var parts: [String] = []
                if let reason = crash.terminationReason, !reason.isEmpty { parts.append(reason) }
                if let type = crash.exceptionType { parts.append("exception \(type)") }
                if let signal = crash.signal { parts.append("signal \(signal)") }
                parts.append("version \(crash.metaData.applicationBuildVersion)")
                let detail = parts.joined(separator: " · ")
                DispatchQueue.main.async {
                    logger.error("APP", "Arrêt relevé par iOS", detail)
                }
            }
        }
    }
}
