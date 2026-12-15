import AppKit
import os

/// Les demandes d'attention des clients, lues là où macOS les pose.
///
/// `NSApp.requestUserAttention` — Dofus l'appelle au début du tour d'un perso dont la fenêtre n'est
/// pas active — ne fait pas sauter l'icône lui-même. AppKit lève sur le processus le drapeau
/// LaunchServices « LSWantsAttention » ; launchservicesd diffuse la notification
/// « wantsAttentionChanged » (documentée par `man lsappinfo`, code 0x233) ; le Dock, abonné, fait
/// sauter l'icône. AppKit rabaisse le drapeau une seconde plus tard (relevé avec
/// `lsappinfo listen +wantsAttentionChanged` : false → true, puis true → false à +1,000 s). On
/// s'abonne à la même notification, et l'on relit le drapeau des clients cinq fois par seconde en
/// filet (moins d'une milliseconde par tour pour quatre clients).
///
/// Le processus est connu exactement : plus d'appariement icône ↔ perso, ni de dépendance au Dock
/// (masqué, sur un autre écran, en pleine animation). Le signal arrive avant même le saut.
///
/// API privées de CoreServices — celles qu'utilisent le Dock, AppKit et `lsappinfo` —, résolues
/// par `dlsym` : un symbole absent laisse `actif` à faux, et la détection par le Dock reprend
/// seule. Aucune autorisation requise ; rien n'est écrit, rien n'est demandé au jeu.
///
/// L'état de l'écoute et de la sonde vit sur `file` ; ce que lit la détection (`actif`, le rappel)
/// sur le fil principal.
final class DemandesAttention: @unchecked Sendable {
    static let shared = DemandesAttention()

    /// D'où vient le signal : la notification, ou la sonde qui la double.
    enum Source: String, Sendable {
        case notification
        case sonde
    }

    // MARK: - Fil principal

    /// L'écoute est en place : la détection par le Dock n'est plus qu'un témoin.
    @MainActor private(set) var actif = false
    /// Appelé sur le fil principal pour chaque processus qui se met à vouloir l'attention.
    @MainActor var quandDemande: ((pid_t, Source) -> Void)?
    /// La dernière demande transmise par processus : la notification et la sonde voient la même.
    @MainActor private var dernieres: [pid_t: TimeInterval] = [:]

    // MARK: - File de l'écoute

    private let file = DispatchQueue(label: "fr.synseria.synfus.demandes-attention", qos: .userInitiated)
    private var pidsSurveilles: [pid_t] = []
    private var etats: [pid_t: Bool] = [:]
    private var sonde: DispatchSourceTimer?
    /// Le jeton de l'abonnement, gardé pour la vie de l'app.
    @MainActor private var abonnement: UnsafeMutableRawPointer?

    private static let journal = Logger(subsystem: "fr.synseria.Synfus", category: "attention")
    /// `kLSNotifyApplicationWantsAttentionChanged`.
    private static let codeVeutAttention: UInt32 = 0x233
    /// La session de l'utilisateur, pour LaunchServices.
    private static let session: Int32 = -2
    /// Une demande dure une seconde ; la notification et la sonde la signalent toutes deux.
    private static let delaiDoublon: TimeInterval = 1.5

    private init() {}

    // MARK: - Les fonctions de CoreServices

    private typealias Gestionnaire = @convention(block)
        (UInt32, Double, CFTypeRef?, CFTypeRef?, Int32, UnsafeMutableRawPointer?) -> Void
    private typealias Programmer = @convention(c)
        (Int32, CFTypeRef?, UnsafeRawPointer, Gestionnaire) -> UnsafeMutableRawPointer?
    private typealias Modifier = @convention(c)
        (UnsafeMutableRawPointer?, UInt32, UnsafePointer<UInt32>?, UInt32, UnsafePointer<UInt32>?,
         CFTypeRef?, CFTypeRef?) -> Int32
    private typealias CopierInfo = @convention(c) (Int32, CFTypeRef?, CFString) -> Unmanaged<CFTypeRef>?
    private typealias ASNDuPid = @convention(c) (CFAllocator?, Int32) -> Unmanaged<CFTypeRef>?
    private typealias Desinscrire = @convention(c) (UnsafeMutableRawPointer?) -> Int32

    /// Des pointeurs de fonctions système et une chaîne constante : rien de mutable.
    private struct Fonctions: @unchecked Sendable {
        let programmer: Programmer
        let modifier: Modifier
        let copierInfo: CopierInfo
        let asnDuPid: ASNDuPid
        /// Facultatif : sert seulement à défaire un abonnement à moitié posé.
        let desinscrire: Desinscrire?
        let cle: CFString
    }

    private static let fonctions: Fonctions? = {
        guard let lien = dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY),
              let programmer = dlsym(lien, "_LSScheduleNotificationOnQueueWithBlock"),
              let modifier = dlsym(lien, "_LSModifyNotification"),
              let copierInfo = dlsym(lien, "_LSCopyApplicationInformationItem"),
              let asnDuPid = dlsym(lien, "_LSASNCreateWithPid")
        else { return nil }
        // La clé exportée : sans elle, rien ne garantit que le drapeau s'appelle encore ainsi.
        guard let cle = dlsym(lien, "_kLSApplicationDesiresAttentionKey")?
            .assumingMemoryBound(to: CFString?.self).pointee
        else { return nil }
        return Fonctions(programmer: unsafeBitCast(programmer, to: Programmer.self),
                         modifier: unsafeBitCast(modifier, to: Modifier.self),
                         copierInfo: unsafeBitCast(copierInfo, to: CopierInfo.self),
                         asnDuPid: unsafeBitCast(asnDuPid, to: ASNDuPid.self),
                         desinscrire: dlsym(lien, "_LSUnscheduleNotificationFunction")
                             .map { unsafeBitCast($0, to: Desinscrire.self) },
                         cle: cle)
    }()

    // MARK: - Ce que la détection appelle

    /// S'abonne (une fois pour toutes) et lance la sonde. Rend `actif`.
    @MainActor @discardableResult
    func demarrer() -> Bool {
        guard !actif else {
            file.async { self.lancerSonde() }
            return true
        }
        guard let fonctions = Self.fonctions else {
            Self.journal.notice("LaunchServices : fonctions introuvables, détection par le Dock seule")
            return false
        }
        let gestionnaire = Self.gestionnaire(cle: fonctions.cle as String)
        let fileBrute = UnsafeRawPointer(Unmanaged.passUnretained(file).toOpaque())
        guard let abonnement = fonctions.programmer(Self.session, nil, fileBrute, gestionnaire) else {
            Self.journal.notice("LaunchServices : abonnement refusé, détection par le Dock seule")
            return false
        }
        var codes = [Self.codeVeutAttention]
        let statut = fonctions.modifier(abonnement, 1, &codes, 0, nil, nil, nil)
        guard statut == 0 else {
            _ = fonctions.desinscrire?(abonnement)
            Self.journal.notice("LaunchServices : abonnement en échec (\(statut, privacy: .public)), détection par le Dock seule")
            return false
        }
        actif = true
        self.abonnement = abonnement
        file.async { self.lancerSonde() }
        Self.journal.notice("LaunchServices : à l'écoute des demandes d'attention")
        return true
    }

    /// Plus de perso à suivre ou réaction coupée : la sonde s'arrête (l'abonnement, qui ne coûte
    /// rien au repos, reste en place).
    @MainActor
    func suspendre() {
        file.async {
            self.sonde?.cancel()
            self.sonde = nil
            self.etats = [:]
        }
    }

    /// Les processus Dofus à sonder.
    @MainActor
    func surveiller(pids: Set<pid_t>) {
        // Les processus disparus n'ont plus de doublon à écarter.
        if dernieres.keys.contains(where: { !pids.contains($0) }) {
            dernieres = dernieres.filter { pids.contains($0.key) }
        }
        let liste = pids.sorted()
        file.async {
            guard liste != self.pidsSurveilles else { return }
            self.pidsSurveilles = liste
            self.etats = self.etats.filter { pids.contains($0.key) }
        }
    }

    // MARK: - Réception

    /// Le bloc que LaunchServices appelle sur `file`. Hors de tout acteur : il ne fait que lire
    /// le dictionnaire reçu et renvoyer un pid au fil principal.
    private static func gestionnaire(cle: String) -> Gestionnaire {
        { code, _, info, asn, _, _ in
            // Appelé sur `file` : la liste des clients sondés s'y lit sans course. Les demandes des
            // autres apps (Messages…) ne regardent pas Synfus.
            guard code == codeVeutAttention,
                  let info = info as? [String: Any],
                  Self.demandeCommence(info: info, cle: cle),
                  let pid = Self.pid(asn: asn),
                  DemandesAttention.shared.pidsSurveilles.contains(pid)
            else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { DemandesAttention.shared.recevoir(pid: pid, source: .notification) }
            }
        }
    }

    /// Le drapeau vient de passer à vrai. Pure : testée.
    static func demandeCommence(info: [String: Any], cle: String) -> Bool {
        guard info[cle] as? Bool == true else { return false }
        return info["LSPreviousValue"] as? Bool != true
    }

    private static func pid(asn: CFTypeRef?) -> pid_t? {
        guard let fonctions, let asn,
              let valeur = fonctions.copierInfo(session, asn, "pid" as CFString)?.takeRetainedValue()
        else { return nil }
        return (valeur as? NSNumber)?.int32Value
    }

    /// Sur `file` : relit le drapeau de chaque client, et signale ceux qui viennent de passer à vrai.
    private func lancerSonde() {
        guard sonde == nil else { return }
        let minuterie = DispatchSource.makeTimerSource(queue: file)
        minuterie.schedule(deadline: .now(), repeating: .milliseconds(200), leeway: .milliseconds(20))
        minuterie.setEventHandler { [weak self] in self?.sonder() }
        minuterie.resume()
        sonde = minuterie
    }

    private func sonder() {
        guard let fonctions = Self.fonctions else { return }
        for pid in pidsSurveilles {
            guard let asn = fonctions.asnDuPid(nil, pid)?.takeRetainedValue() else { continue }
            let valeur = fonctions.copierInfo(Self.session, asn, fonctions.cle)?.takeRetainedValue()
            let veut = (valeur as? Bool) ?? false
            let avant = etats[pid] ?? false
            etats[pid] = veut
            if veut, !avant {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { DemandesAttention.shared.recevoir(pid: pid, source: .sonde) }
                }
            }
        }
    }

    @MainActor
    private func recevoir(pid: pid_t, source: Source) {
        let maintenant = ProcessInfo.processInfo.systemUptime
        if let derniere = dernieres[pid], maintenant - derniere < Self.delaiDoublon {
            Self.journal.notice("pid \(pid, privacy: .public) : demande vue aussi par \(source.rawValue, privacy: .public)")
            return
        }
        dernieres[pid] = maintenant
        Self.journal.notice("pid \(pid, privacy: .public) : demande d'attention (\(source.rawValue, privacy: .public))")
        quandDemande?(pid, source)
    }
}
