import SwiftUI

/// What the GIF picker is showing, shared by every screen.
@MainActor
final class GifLibrary: ObservableObject {
    static let enabledSetting = "gifs"
    static let favouritesSetting = "gifs.favourites"
    /// Nil shows the favourites.
    typealias Tab = GifKind?

    @Published var query = ""
    @Published var tab: Tab = .gifs
    /// The kind to go back to when a search starts from the favourites.
    private(set) var kind = GifKind.gifs
    @Published private(set) var results: [Gif] = []
    @Published private(set) var favourites: [Gif]
    @Published private(set) var problem: String?
    @Published private(set) var isLoading = false
    private var next: Int?
    /// Counts searches, so a late answer to an old one is ignored.
    private var search = 0

    let client: GifClient

    init(client: GifClient = GifClient()) {
        self.client = client
        favourites = UserDefaults.standard.data(forKey: Self.favouritesSetting)
            .flatMap { try? JSONDecoder().decode([Gif].self, from: $0) } ?? []
    }

    var shown: [Gif] { tab == nil ? favourites : results }

    func reload() async {
        if let tab { kind = tab }
        search += 1
        results = []
        next = 1
        problem = nil
        await loadMore()
    }

    func loadMore() async {
        guard let number = next else { return }
        let search = search
        next = nil
        isLoading = true
        do {
            let page = try await client.page(number, of: kind, query: query.trimmingCharacters(in: .whitespaces))
            guard !Task.isCancelled, search == self.search else { return }
            let known = Set(results.map(\.id))
            results += page.gifs.filter { !known.contains($0.id) }
            next = page.hasNext && !page.gifs.isEmpty ? number + 1 : nil
            if results.isEmpty { problem = "Nothing found." }
        } catch {
            // A newer search has replaced this one, and will turn the spinner off.
            if Task.isCancelled || search != self.search || error is CancellationError { return }
            next = number
            problem = (error as? GifError ?? .unusable).localizedDescription
        }
        isLoading = false
    }

    func isFavourite(_ gif: Gif) -> Bool { favourites.contains { $0.id == gif.id } }

    func toggleFavourite(_ gif: Gif) {
        if isFavourite(gif) { favourites.removeAll { $0.id == gif.id } } else { favourites.insert(gif, at: 0) }
        UserDefaults.standard.set(try? JSONEncoder().encode(favourites), forKey: Self.favouritesSetting)
    }

    /// Downloads the full GIF, or says why it could not.
    func clip(_ gif: Gif) async -> GifClip? {
        problem = nil
        do {
            let data = try await client.picture(gif.full)
            guard let clip = await Task.detached(operation: { GifClip(data: data) }).value else { throw GifError.unusable }
            return Task.isCancelled ? nil : clip
        } catch {
            if !(error is CancellationError) { problem = (error as? GifError ?? .unusable).localizedDescription }
            return nil
        }
    }
}

/// The search box, a tab for each kind, and the pictures.
struct GifPicker: View {
    @ObservedObject var library: GifLibrary
    let add: (GifClip) -> Void

    @State private var picked: Gif?

    var body: some View {
        VStack(spacing: 8) {
            // KLIPY's terms ask for this wording, and for its logo beside it.
            HStack(spacing: 8) {
                TextField("Search KLIPY", text: $library.query)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: library.query) { library.tab = library.tab ?? library.kind }
                poweredBy
            }
            HStack(spacing: 4) {
                ForEach(GifKind.allCases, id: \.self) { kind in tab(kind, name: kind.name) { Text(kind.name) } }
                tab(nil, name: "Favourites") { Image(systemName: "star.fill") }.frame(width: 32)
            }
            content
        }
        .padding(10)
        .frame(width: 320, height: 380)
        .task(id: Request(query: library.query, tab: library.tab)) {
            if library.tab == nil { return }
            // Wait for a pause in typing.
            if !library.query.isEmpty { try? await Task.sleep(for: .milliseconds(400)) }
            if !Task.isCancelled { await library.reload() }
        }
        .task(id: picked) {
            guard let gif = picked else { return }
            let clip = await library.clip(gif)
            guard !Task.isCancelled else { return }
            picked = nil
            if let clip { add(clip) }
        }
    }

    static var logo = Bundle.main.image(forResource: "PoweredByKlipy")

    @ViewBuilder private var poweredBy: some View {
        if let logo = Self.logo {
            Image(nsImage: logo).resizable().scaledToFit().frame(height: 15).accessibilityLabel("Powered by KLIPY")
        } else {
            Text("Powered by KLIPY").font(.system(size: 10, weight: .medium))  // Outside the built app, such as in tests.
        }
    }

    private struct Request: Equatable {
        let query: String
        let tab: GifLibrary.Tab
    }

    private func tab(_ tab: GifLibrary.Tab, name: String, @ViewBuilder label: () -> some View) -> some View {
        Button { library.tab = tab } label: {
            label().font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity).frame(height: 24)
                .background(library.tab == tab ? .white.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(library.tab == tab ? .isSelected : [])
    }

    private var columns: Int { library.tab?.columns ?? 3 }

    private var content: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(spacing: 6), count: columns), spacing: 6) {
                ForEach(library.shown) { gif in
                    GifCell(gif: gif, client: library.client, height: columns > 2 ? 200 / CGFloat(columns) : 100, isPicked: picked == gif, isFavourite: library.isFavourite(gif),
                            pick: { picked = gif }, favourite: { library.toggleFavourite(gif) })
                        .onAppear {
                            if library.tab != nil, gif == library.results.last { Task { await library.loadMore() } }
                        }
                }
            }
            if library.tab == nil, library.favourites.isEmpty {
                note("Press the star on anything to keep it here.")
            }
            if library.tab != nil, library.isLoading { ProgressView().controlSize(.small).padding() }
        }
        .safeAreaInset(edge: .bottom, spacing: 4) {
            if let problem = library.problem, library.tab != nil || !library.favourites.isEmpty {
                VStack(spacing: 4) {
                    note(problem)
                    if library.tab != nil { Button("Try again") { Task { await library.reload() } }.controlSize(.small) }
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
                .background(Color(white: 0.13))
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal)
    }
}

private struct GifCell: View {
    let gif: Gif
    let client: GifClient
    let height: CGFloat
    let isPicked: Bool
    let isFavourite: Bool
    let pick: () -> Void
    let favourite: () -> Void
    @State private var image: NSImage?
    @State private var isHovered = false

    var body: some View {
        Button(action: pick) {
            ZStack {
                Color.white.opacity(0.08)
                if let image { MovingImage(image: image) }
                if isPicked {
                    Color.black.opacity(0.5)
                    ProgressView().controlSize(.small)
                }
            }
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(gif.title)
        .accessibilityLabel(gif.title)
        .onHover { isHovered = $0 }
        .overlay(alignment: .topTrailing) {
            Button(action: favourite) {
                Image(systemName: isFavourite ? "star.fill" : "star")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isFavourite ? .yellow : .white)
                    .frame(width: 24, height: 24)
                    .background(.black.opacity(0.55), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(3)
            // Small pictures would disappear behind their stars.
            .opacity(height >= 100 || isFavourite || isHovered ? 1 : 0)
            .onHover { isHovered = $0 }
            .accessibilityLabel(isFavourite ? "Remove from favourites" : "Add to favourites")
        }
        .task { if let data = try? await client.picture(gif.preview) { image = NSImage(data: data) } }
    }
}

/// SwiftUI's own images do not play GIFs.
private struct MovingImage: NSViewRepresentable {
    let image: NSImage

    final class View: NSImageView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }  // Leave clicks to the button around it.
    }

    func makeNSView(context: Context) -> View {
        let view = View()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.animates = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.image = image
        return view
    }

    func updateNSView(_ view: View, context: Context) {}
}
