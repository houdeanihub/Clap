import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var settings: AppSettings

    @State private var query = ""
    @State private var importing = false
    @State private var playing: Game?
    @State private var editing: Game?
    @State private var notice: String?

    private var filtered: [Game] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? library.games : library.games.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    TextField("", text: $query, prompt: Text("Bibliothek durchsuchen").foregroundColor(Theme.muted))
                        .font(.outfit(16))
                        .padding(.horizontal, 16)
                        .frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
                        .padding(.bottom, 18)

                    if query.isEmpty, let recent = library.games.first(where: { $0.lastPlayed != nil }) {
                        hero(recent).padding(.bottom, 22)
                    }

                    Text("Alle Spiele").font(.outfit(13, .semibold)).foregroundColor(Theme.muted).padding(.bottom, 10)
                    if filtered.isEmpty {
                        emptyState
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 14)], spacing: 18) {
                            ForEach(filtered) { card($0) }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 40)
            }
            if library.unpacking {
                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        ProgressView().tint(Theme.bg)
                        Text("Entpacke 7z … das kann etwas dauern").font(.outfit(14, .semibold)).foregroundColor(Theme.bg)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(Capsule().fill(Theme.ink))
                    .padding(.bottom, 24)
                }
            } else if let notice {
                VStack {
                    Spacer()
                    Text(notice).font(.outfit(14, .semibold)).foregroundColor(Theme.bg)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .background(Capsule().fill(Theme.ink))
                        .padding(.bottom, 24)
                }
                .transition(.opacity)
            }
        }
        .foregroundColor(Theme.ink)
        .preferredColorScheme(.dark)
        .onAppear { library.refresh() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            guard case let .success(urls) = result else { return }
            Task {
                let n = await library.importFiles(urls)
                show(n == 0 ? "Keine 3DS-Datei erkannt (.3ds, .cci, .7z …)" : n == 1 ? "Spiel hinzugefügt" : "\(n) Spiele hinzugefügt")
            }
        }
        .fullScreenCover(item: $playing) { game in
            GameView(game: game).environmentObject(settings).environmentObject(library)
        }
        .sheet(item: $editing) { game in
            EditGameSheet(game: game).environmentObject(library)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 4).fill(Theme.accent).frame(width: 30, height: 18)
                RoundedRectangle(cornerRadius: 4).fill(Theme.accent.opacity(0.6)).frame(width: 24, height: 18)
            }
            Text("Clap").font(.outfit(32, .heavy))
            Spacer()
            Button { importing = true } label: {
                Text("+ Spiel").font(.outfit(16, .semibold)).foregroundColor(Theme.accentInk)
                    .padding(.horizontal, 16).frame(height: 44)
                    .background(Capsule().fill(Theme.accent))
            }
        }
        .padding(.bottom, 16)
    }

    private func hero(_ game: Game) -> some View {
        HStack(spacing: 16) {
            CoverView(game: game).frame(width: 120)
            VStack(alignment: .leading, spacing: 2) {
                Text("Weiterspielen").font(.outfit(14, .semibold)).foregroundColor(Theme.accent)
                Text(game.name).font(.outfit(24, .bold)).lineLimit(2)
                Text(game.lastPlayed?.clapAgo ?? "").font(.outfit(14)).foregroundColor(Theme.muted).padding(.bottom, 8)
                Button { playing = game } label: {
                    Text("Fortsetzen").font(.outfit(16, .semibold)).foregroundColor(Theme.bg)
                        .padding(.horizontal, 18).frame(height: 44)
                        .background(Capsule().fill(Theme.ink))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x2A1A1F), Theme.panel], startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.line))
    }

    private func card(_ game: Game) -> some View {
        Button { playing = game } label: {
            VStack(alignment: .leading, spacing: 0) {
                CoverView(game: game)
                Text(game.name).font(.outfit(16, .semibold)).lineLimit(1).padding(.top, 8)
                Text(game.lastPlayed?.clapAgo ?? "Noch nie gespielt").font(.outfit(13)).foregroundColor(Theme.muted)
            }
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Button { editing = game } label: {
                Text("•••").font(.outfit(13, .heavy))
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.55)))
                    .frame(width: 44, height: 44)
            }
            .padding(2)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Text(query.isEmpty ? "Noch keine Spiele" : "Nichts gefunden.").font(.outfit(18, .semibold))
            if query.isEmpty {
                Text("Tippe auf „+ Spiel“ oder lege deine eigenen .3ds- oder .7z-Dateien in der Dateien-App unter Auf meinem iPhone → Clap → Games ab.")
                    .font(.outfit(14)).foregroundColor(Theme.muted).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private func show(_ text: String) {
        withAnimation { notice = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { withAnimation { notice = nil } }
    }
}

struct EditGameSheet: View {
    let game: Game
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var pick: PhotosPickerItem?
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Spiel bearbeiten").font(.outfit(22, .bold))
            Text("Name").font(.outfit(13, .semibold)).foregroundColor(Theme.muted)
            TextField("Name", text: $name)
                .font(.outfit(16))
                .padding(.horizontal, 12).frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel2))
            HStack(spacing: 14) {
                CoverView(game: game).frame(width: 96)
                VStack(alignment: .leading, spacing: 6) {
                    PhotosPicker(selection: $pick, matching: .images) {
                        Text("Cover wählen").font(.outfit(16, .semibold)).foregroundColor(Theme.bg)
                            .padding(.horizontal, 18).frame(height: 44)
                            .background(Capsule().fill(Theme.ink))
                    }
                    Text(game.id).font(.outfit(13)).foregroundColor(Theme.muted).lineLimit(2)
                }
            }
            Spacer()
            HStack(spacing: 10) {
                Button { confirmDelete = true } label: {
                    Text("Löschen").foregroundColor(Color(hex: 0xFF8A7A))
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(Capsule().fill(Color(hex: 0x323743)))
                }
                Button {
                    library.rename(game, to: name)
                    dismiss()
                } label: {
                    Text("Fertig").foregroundColor(Theme.accentInk)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(Capsule().fill(Theme.accent))
                }
            }
            .font(.outfit(16, .semibold))
        }
        .padding(20)
        .foregroundColor(Theme.ink)
        .background(Theme.panel.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
        .onAppear { name = game.name }
        .onChange(of: pick) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    library.setCover(game, image: img)
                }
            }
        }
        .confirmationDialog("„\(game.name)“ wirklich löschen? Die Spieldatei und alle Spielstände werden entfernt.",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                library.delete(game)
                dismiss()
            }
        }
    }
}
