import CoreLocation
import SwiftUI
import UniformTypeIdentifiers

private struct DocumentCSV: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    let donnees: Data

    init(url: URL) throws {
        donnees = try Data(contentsOf: url)
    }

    init(configuration: ReadConfiguration) throws {
        guard let contenu = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        donnees = contenu
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: donnees)
    }
}

struct CollecteView: View {
    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    SimulationCompiegne()
                        .navigationTitle("J’attends le bus")
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    Label("J’attends le bus", systemImage: "mappin.and.ellipse")
                }
                NavigationLink {
                    PassagerView()
                } label: {
                    Label("Je suis dans le bus", systemImage: "bus.fill")
                }
            }
            .navigationTitle("Bus à Compiègne")
        }
    }
}

private struct PassagerView: View {
    @StateObject private var collecte = GestionnaireCollecte()
    @AppStorage("serveurPassager") private var serveur = "http://localhost:8765"
    @State private var erreurAdresse: String?
    @State private var adresseConfirmee: URL?
    @State private var demanderAccord = false

    @State private var document: DocumentCSV?
    @State private var exporter = false
    @State private var nomExport = "acquisition"
    @State private var statutExport: String?

    private func preparerExport(_ url: URL) {
        do {
            document = try DocumentCSV(url: url)
            nomExport = url.deletingPathExtension().lastPathComponent
            statutExport = nil
            exporter = true
        } catch {
            statutExport = "Lecture du CSV impossible : " + error.localizedDescription
        }
    }

    var body: some View {
        Group {
            List {
                Section("Serveur de réception") {
                    TextField("Adresse du serveur", text: $serveur)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .keyboardType(.URL).disabled(collecte.etat != .inactive)
                    Text("Sur le simulateur, lance le serveur fourni sur ton Mac. Sur iPhone, indique l’adresse du Mac sur le même Wi-Fi.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let erreurAdresse { Text(erreurAdresse).foregroundStyle(.red) }
                }
                if let statutExport {
                    Text(statutExport).font(.footnote)
                }
                Section("Session") {
                    LabeledContent("État", value: collecte.etat.rawValue)
                    LabeledContent("Mesures reçues", value: String(collecte.nombreMesures))
                    if collecte.etat == .inactive {
                        Button("Démarrer l’envoi de ma position") {
                            guard let u = URL(string: serveur.trimmingCharacters(in: .whitespacesAndNewlines)),
                                ["http", "https"].contains(u.scheme?.lowercased() ?? ""),
                                u.host != nil, u.user == nil, u.password == nil, u.query == nil,
                                u.fragment == nil, ["", "/"].contains(u.path) else {
                                erreurAdresse = "Saisis une adresse comme http://localhost:8765."
                                return
                            }
                            erreurAdresse = nil
                            adresseConfirmee = u
                            demanderAccord = true
                        }
                    } else {
                        Button("Arrêter la collecte", role: .destructive) { collecte.arreter() }
                    }
                    LabeledContent("Confirmées par le serveur", value: String(collecte.confirmes))
                    LabeledContent("En attente d’envoi", value: String(collecte.enAttente))
                    if !collecte.etatReseau.isEmpty && collecte.etat == .active { Text(collecte.etatReseau).font(.footnote) }
                    if let message = collecte.message { Text(message).foregroundStyle(.secondary) }
                }
                if !collecte.trajets.isEmpty {
                    Section("Trajets enregistrés") {
                        ForEach(collecte.trajets, id: \.self) { url in
                            Button { preparerExport(url) } label: {
                                VStack(alignment: .leading) {
                                    Label("Exporter le CSV", systemImage: "square.and.arrow.up")
                                    Text(String(url.deletingPathExtension().lastPathComponent
                                        .components(separatedBy: "_")[0].dropFirst(7)) + " (UTC)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                Section("Dernière mesure") {
                    if let p = collecte.dernierePosition {
                        LabeledContent("Latitude", value: valeur(p.coordinate.latitude, decimales: 6) + "°")
                        LabeledContent("Longitude", value: valeur(p.coordinate.longitude, decimales: 6) + "°")
                        LabeledContent("Heure", value: p.timestamp.formatted(date: .omitted, time: .standard))
                        LabeledContent("Précision", value: valeur(p.horizontalAccuracy, decimales: 1) + " m")
                        LabeledContent("Vitesse", value: p.speed >= 0 ? valeur(p.speed * 3.6, decimales: 1) + " km/h" : "Indisponible")
                        LabeledContent("Cap", value: p.course >= 0 ? valeur(p.course, decimales: 0) + "°" : "Indisponible")
                    } else {
                        Text("En attente d’une première mesure.").foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Je suis dans le bus")
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear { if collecte.etat != .inactive { collecte.arreter() } }
            .fileExporter(isPresented: $exporter, document: document,
                          contentType: .commaSeparatedText, defaultFilename: nomExport) { resultat in
                switch resultat {
                case .success(let url):
                    statutExport = "CSV enregistré : " + url.lastPathComponent
                case .failure(let erreur):
                    let cause = erreur as NSError
                    if cause.domain != NSCocoaErrorDomain || cause.code != NSUserCancelledError {
                        statutExport = "Export impossible : " + erreur.localizedDescription
                    }
                }
            }
            .alert("Envoyer ma position ?", isPresented: $demanderAccord) {
                Button("Refuser", role: .cancel) {}
                Button("Accepter") {
                    if let url = adresseConfirmee { collecte.demarrer(serveur: url) }
                }
            } message: {
                Text("Pendant cette session, les positions GPS et un identifiant aléatoire sont envoyés à \(adresseConfirmee?.absoluteString ?? serveur). Les mesures en attente pour ce serveur seront aussi envoyées. Tu peux arrêter à tout moment.")
            }
        }
    }

    private func valeur(_ mesure: Double, decimales: Int) -> String {
        mesure.formatted(.number.precision(.fractionLength(decimales)))
    }
}
