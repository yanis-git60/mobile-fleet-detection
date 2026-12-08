import Foundation
import Combine
import CoreLocation

final class GestionnaireCollecte: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Etat: String {
        case inactive = "Inactive"
        case autorisation = "En attente d’autorisation"
        case active = "Active"
    }

    @Published private(set) var etat = Etat.inactive
    @Published private(set) var dernierePosition: CLLocation?
    @Published private(set) var nombreMesures = 0
    @Published private(set) var message: String?

    @Published private(set) var trajets: [URL] = []
    private var fichierCourant: URL?
    private let identifiantMobile: String = {
        let cle = "identifiantMobileV2"
        if let id = UserDefaults.standard.string(forKey: cle) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: cle)
        return id
    }()
    private let formatDate: ISO8601DateFormatter = {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format
    }()

    private func dossierTrajets() throws -> URL {
        let fichiers = FileManager.default
        let documents = try fichiers.url(for: .documentDirectory, in: .userDomainMask,
                                         appropriateFor: nil, create: true)
        let dossier = documents.appendingPathComponent("Trajets", isDirectory: true)
        try fichiers.createDirectory(at: dossier, withIntermediateDirectories: true)
        return dossier
    }

    private func chargerTrajets() {
        do {
            let fichiers = try FileManager.default.contentsOfDirectory(
                at: dossierTrajets(), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            trajets = fichiers.filter { $0.pathExtension == "csv" }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
        } catch {
            message = "Lecture des trajets impossible : " + error.localizedDescription
        }
    }

    private func enregistrer(_ p: CLLocation) throws {
        let champs = [identifiantMobile, formatDate.string(from: p.timestamp),
                      String(p.coordinate.latitude), String(p.coordinate.longitude),
                      String(p.horizontalAccuracy), p.speed >= 0 ? String(p.speed) : "",
                      p.course >= 0 ? String(p.course) : ""]
        let ligne = champs.joined(separator: ",") + "\n"
        if let url = fichierCourant {
            let fichier = try FileHandle(forWritingTo: url)
            defer { try? fichier.close() }
            try fichier.seekToEnd()
            try fichier.write(contentsOf: Data(ligne.utf8))
        } else {
            let date = formatDate.string(from: debut).replacingOccurrences(of: ":", with: "-")
            let nom = "Trajet-" + date + "_" + UUID().uuidString + ".csv"
            let url = try dossierTrajets().appendingPathComponent(nom)
            let entete = "id_mobile,horodatage_utc,latitude,longitude,precision_m,vitesse_m_s,cap_deg\n"
            try Data((entete + ligne).utf8).write(to: url, options: .atomic)
            fichierCourant = url
        }
    }

    @Published private(set) var enAttente = 0
    @Published private(set) var confirmes = 0
    @Published private(set) var etatReseau = ""
    private var destination: URL?
    private var dossierEnvoi: URL?
    private var file: [URL] = []
    private var requete: URLSessionDataTask?
    private var relance: Timer?
    private var session = UUID()

    private struct Mesure: Encodable {
        let id, mobile, instant: String
        let latitude, longitude, precision: Double
        let vitesse, cap: Double?
    }

    private func preparerFile(_ serveur: URL) throws {
        let documents = try FileManager.default.url(for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: true)
        let cle = Data(serveur.absoluteString.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
        let dossier = documents.appendingPathComponent("EnAttente").appendingPathComponent(cle)
        try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        file = try FileManager.default.contentsOfDirectory(at: dossier, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        dossierEnvoi = dossier
        destination = serveur.appendingPathComponent("positions")
        enAttente = file.count
    }

    private func mettreEnAttente(_ p: CLLocation) throws {
        guard let dossier = dossierEnvoi else { throw CocoaError(.fileNoSuchFile) }
        let id = UUID().uuidString.lowercased()
        let m = Mesure(id: id, mobile: identifiantMobile, instant: formatDate.string(from: p.timestamp),
            latitude: p.coordinate.latitude, longitude: p.coordinate.longitude, precision: p.horizontalAccuracy,
            vitesse: p.speed >= 0 ? p.speed : nil, cap: p.course >= 0 ? p.course : nil)
        let url = dossier.appendingPathComponent(String(Int64(p.timestamp.timeIntervalSince1970 * 1000))
            + "_" + id + ".json")
        try JSONEncoder().encode(m).write(to: url, options: .atomic)
        file.append(url)
        enAttente = file.count
    }

    private func transmettre() {
        guard etat == .active, requete == nil, relance == nil, let url = file.first,
              let destination = destination else { return }
        let token = session
        var post = URLRequest(url: destination)
        post.httpMethod = "POST"
        post.timeoutInterval = 5
        post.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let id = String(url.deletingPathExtension().lastPathComponent.split(separator: "_").last ?? "")
        do { post.httpBody = try Data(contentsOf: url) }
        catch { programmerRelance("Lecture du point impossible."); return }
        let task = URLSession.shared.dataTask(with: post) { [weak self] data, response, _ in
            DispatchQueue.main.async {
                guard let self = self, self.session == token else { return }
                self.requete = nil
                let retour = data.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      retour?["id"] == id else {
                    self.programmerRelance("En attente du serveur.")
                    return
                }
                do { try FileManager.default.removeItem(at: url) }
                catch { self.programmerRelance("Confirmation locale en attente."); return }
                self.file.removeFirst()
                self.enAttente = self.file.count
                self.confirmes += 1
                self.etatReseau = "Réception confirmée par le serveur."
                self.transmettre()
            }
        }
        requete = task
        task.resume()
    }

    private func programmerRelance(_ info: String) {
        etatReseau = info + " Nouvelle tentative dans 5 s."
        relance = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
            self?.relance = nil
            self?.transmettre()
        }
    }

    private let gps = CLLocationManager()
    private var debut = Date.distantFuture

    override init() {
        super.init()
        chargerTrajets()
        gps.delegate = self
        gps.desiredAccuracy = kCLLocationAccuracyBest
        gps.distanceFilter = kCLDistanceFilterNone
    }

    func demarrer(serveur: URL) {
        guard etat == .inactive else { return }
        do { try preparerFile(serveur) }
        catch { message = "File d’envoi inaccessible : " + error.localizedDescription; return }
        session = UUID()
        confirmes = 0
        etatReseau = ""
        fichierCourant = nil
        etat = .autorisation
        message = nil
        dernierePosition = nil
        nombreMesures = 0
        if gps.authorizationStatus == .notDetermined {
            gps.requestWhenInUseAuthorization()
        } else {
            appliquerAutorisation()
        }
    }

    func arreter() {
        etat = .inactive
        session = UUID()
        requete?.cancel()
        requete = nil
        relance?.invalidate()
        relance = nil
        gps.stopUpdatingLocation()
        fichierCourant = nil
        message = nil
        chargerTrajets()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        appliquerAutorisation()
    }

    private func appliquerAutorisation() {
        guard etat != .inactive else { return }
        switch gps.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            if etat == .autorisation {
                debut = Date()
                etat = .active
                gps.startUpdatingLocation()
                transmettre()
            }
        case .denied, .restricted:
            arreter()
            message = "Accès à la position indisponible. Vérifie les réglages de localisation de l’app."
        case .notDetermined:
            break
        @unknown default:
            arreter()
            message = "Autorisation de localisation inconnue."
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard etat == .active else { return }
        for position in locations where position.horizontalAccuracy >= 0 && position.timestamp >= debut {
            if let precedente = dernierePosition, position.timestamp <= precedente.timestamp { continue }
            do {
                try enregistrer(position)
                try mettreEnAttente(position)
            } catch {
                arreter()
                message = "Enregistrement du point impossible : " + error.localizedDescription
                return
            }
            dernierePosition = position
            nombreMesures += 1
            transmettre()
            message = nil
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard etat != .inactive else { return }
        if (error as? CLError)?.code == .locationUnknown {
            message = "Recherche du signal GPS…"
        } else {
            arreter()
            message = error.localizedDescription
        }
    }
}
