import SwiftUI

struct LibraryView: View {
    @ObservedObject var library: Library
    @ObservedObject var art: BoxArt
    let play: (Game) -> Void
    let options: () -> OptionsView

    @State private var isChoosing = false
    @State private var isShowingOptions = false
    @State private var toDelete: Game?
    private let device = UIDevice.current.localizedModel // "iPhone", "iPad"

    var body: some View {
        NavigationStack {
            Group {
                if library.games.isEmpty { empty } else { grid }
            }
            .navigationTitle("nagori3k")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { isShowingOptions = true } label: { Label("Options", systemImage: "gearshape") } }
                ToolbarItem { Button { isChoosing = true } label: { Label("Add a game", systemImage: "plus") } }
            }
            .safeAreaInset(edge: .top) { if let message = library.message { notice(message) } }
        }
        .overlay { if let adding = library.adding { progress(adding) } }
        .sheet(isPresented: $isShowingOptions, content: options)
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: Library.types) { result in
            switch result {
            case .success(let url): library.add(url)
            case .failure(let error): library.message = error.localizedDescription
            }
        }
        .alert("Delete \(toDelete?.title ?? "")?", isPresented: Binding { toDelete != nil } set: { if !$0 { toDelete = nil } }, presenting: toDelete) { game in
            Button("Delete", role: .destructive) { library.delete(game); art.forget(game) }
        } message: { _ in
            Text("The disc image is removed from this \(device). Its saves and high scores are kept, and are there if you add it again.")
        }
        // Games can come and go in the Files app.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in library.scan() }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 200), spacing: 24)], spacing: 28) {
                ForEach(library.games) { game in
                    Button { play(game) } label: { GameTile(game: game, image: art.images[game.url]) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Play", systemImage: "play") { play(game) }
                            Button("Delete…", systemImage: "trash", role: .destructive) { toDelete = game }
                        }
                        .task { await art.fetch(game) }
                }
            }
            .padding(24)
        }
    }

    private var empty: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: "opticaldisc").font(.system(size: 52)).foregroundStyle(.secondary)
                Text("No games yet").font(.title3)
                Text("Add a disc image (.iso or .chd) of a NUON game you own. It is copied to this \(device). You can also put it in the nagori3k folder in the Files app.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
                Button("Add a game…") { isChoosing = true }.buttonStyle(.borderedProminent).controlSize(.large)
            }
            .padding(32)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
    }

    private func notice(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(message).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
            Button("Close", systemImage: "xmark") { library.message = nil }.labelStyle(.iconOnly)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
    }

    private func progress(_ adding: Library.Adding) -> some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("Adding \(adding.name)").font(.headline).multilineTextAlignment(.center)
                ProgressView(value: adding.done)
                Text(adding.done, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary)
                Button("Cancel", role: .cancel) { library.cancelAdding() }.buttonStyle(.bordered)
            }
            .padding(24)
            .frame(maxWidth: 320)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
    }
}

struct GameTile: View {
    let game: Game
    let image: UIImage?

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
                } else {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.12)], startPoint: .top, endPoint: .bottom))
                    Text(game.title).font(.headline).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center).padding(12)
                }
            }
            .frame(width: 140, height: 198)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            Text(game.title).font(.callout).lineLimit(2).multilineTextAlignment(.center).frame(width: 140)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(game.title)
    }
}
