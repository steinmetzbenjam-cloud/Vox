import SwiftUI

/// Une enveloppe autour de Vox (l'application web publiée sur GitHub Pages).
/// Elle existe pour une raison : iOS ne propose que les vraies applications
/// dans « Partager », jamais une page ajoutée à l'écran d'accueil.
@main
struct VoxApp: App {
    @State private var pont = Pont()

    var body: some Scene {
        WindowGroup {
            ZStack {
                Color("Fond")
                VueWeb(pont: pont)
                if pont.injoignable {
                    ContentUnavailableView {
                        Label("Vox n’a pas pu s’ouvrir", systemImage: "wifi.slash")
                    } description: {
                        Text("La toute première ouverture a besoin d’Internet. Ensuite, Vox fonctionne hors ligne.")
                    } actions: {
                        Button("Réessayer") { pont.charger() }
                            .buttonStyle(.borderedProminent)
                    }
                    .background(Color("Fond"))
                }
            }
            .ignoresSafeArea()
            .onOpenURL { pont.recevoir($0) }
            .alert("Fichier illisible", isPresented: $pont.fichierIllisible) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}

struct VueWeb: UIViewRepresentable {
    let pont: Pont
    func makeUIView(context: Context) -> UIView { pont.vue }
    func updateUIView(_ vue: UIView, context: Context) {}
}
