import SwiftUI
import UniformTypeIdentifiers

extension Color {
    static let tide = Color(red: 0.30, green: 0.92, blue: 0.80)
    static let tideLight = Color(red: 0.36, green: 0.77, blue: 0.66)
}

struct BrandMark: View {
    var size: CGFloat = 40
    var body: some View {
        Image(nsImage: Bundle.main.url(forResource: "Brand", withExtension: "png").flatMap { NSImage(contentsOf: $0) } ?? NSImage())
            .resizable().interpolation(.high).scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel("TorrentCapital")
    }
}
struct ContentView: View {
    @EnvironmentObject private var store: Store
    @State private var showInspector = true
    @State private var removeTorrent: Torrent?
    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 12) {
                    BrandMark()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TorrentCapital").lineLimit(1).minimumScaleFactor(0.8).font(.system(size: 17, weight: .semibold, design: .rounded))
                        Text("Tudo no seu ritmo.").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.horizontal, 18).padding(.top, 20)
                VStack(alignment: .leading, spacing: 6) {
                    Text("BIBLIOTECA").font(.system(size: 10, weight: .semibold)).tracking(1.8).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.bottom, 6)
                    ForEach(LibraryFilter.allCases) { filter in
                        Button { store.filter = filter } label: {
                            HStack(spacing: 10) {
                                Image(systemName: filter.symbol).frame(width: 18)
                                Text(filter.rawValue)
                                Spacer(minLength: 2)
                                Text("\(store.torrents.filter { filter.includes($0) }.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .foregroundStyle(store.filter == filter ? Color.tide : Color.primary)
                            .background(store.filter == filter ? Color.tide.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(store.filter == filter ? .isSelected : [])
                    }
                }.padding(12).oceanGlass(radius: 20).padding(.horizontal, 12)
                Spacer()
                VStack(alignment: .leading, spacing: 10) {
                    Label(store.ready ? "Motor conectado" : "Iniciando motor…", systemImage: store.ready ? "circle.fill" : "circle.dotted")
                        .font(.caption).foregroundStyle(store.ready ? Color.tide : .secondary)
                    Text("Downloads organizados.\nArquivos sob seu controle.").font(.caption).foregroundStyle(.tertiary).lineSpacing(3)
                }.padding(20)
            }
            .background(.ultraThinMaterial)
            .navigationSplitViewColumnWidth(min: 235, ideal: 250, max: 280)
        } detail: {
            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(store.filter.rawValue).font(.system(size: 27, weight: .semibold, design: .rounded))
                        Text(store.torrents.isEmpty ? "Seu próximo download começa aqui." : "\(store.torrents.count) torrents na sua biblioteca")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { store.source = ""; store.showAdd = true } label: { Label("Adicionar torrent", systemImage: "plus") }
                        .buttonStyle(.borderedProminent).tint(.tide).controlSize(.large).disabled(!store.ready)
                }.padding(26)
                HStack(spacing: 14) {
                    MetricCard(title: "Download", value: speed(store.totalDown), symbol: "arrow.down", color: .tide)
                    MetricCard(title: "Upload", value: speed(store.totalUp), symbol: "arrow.up", color: .cyan)
                    MetricCard(title: "Na fila", value: "\(store.torrents.filter { $0.status == "queued" }.count)", symbol: "line.3.horizontal.decrease", color: .secondary)
                }.padding(.horizontal, 26).padding(.bottom, 24)
                Divider()
                HSplitView {
                    library.frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                    if showInspector, let torrent = store.current {
                        InspectorView(torrent: torrent, remove: { removeTorrent = torrent })
                            .frame(minWidth: 260, idealWidth: 290, maxWidth: 380, maxHeight: .infinity)
                    }
                }
                Divider()
                HStack {
                    Circle().fill(store.ready ? Color.tide : .orange).frame(width: 6, height: 6)
                    Text(store.ready ? "\(store.settings.max_active) downloads simultâneos" : "Preparando sua biblioteca…")
                    Spacer()
                    Text(store.settings.download_kib == 0 ? "Sem limite de download" : "Limite: \(store.settings.download_kib) KiB/s")
                }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 24).padding(.vertical, 11)
            }
            .background { OceanBackdrop() }
            .toolbar {
                ToolbarItemGroup {
                    Button { store.chooseTorrent() } label: { Label("Abrir .torrent", systemImage: "doc.badge.plus") }.help("Abrir arquivo .torrent (⌘O)").disabled(!store.ready)
                    Button { showInspector.toggle() } label: { Label("Mostrar detalhes", systemImage: "sidebar.right") }.help("Mostrar ou ocultar detalhes")
                }
            }
            .searchable(text: $store.search, placement: .toolbar, prompt: "Buscar torrents")
        }
        .preferredColorScheme(.dark)
        .tint(.tide)
        .sheet(isPresented: $store.showAdd) { AddTorrentView(initialSource: store.source).environmentObject(store) }
        .alert("Não foi possível concluir", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            if !store.ready { Button("Tentar novamente") { Task { await store.start() } } }
            Button("Fechar", role: .cancel) { store.error = nil }
        } message: { Text(store.error ?? "") }
        .confirmationDialog("Remover da biblioteca?", isPresented: Binding(get: { removeTorrent != nil }, set: { if !$0 { removeTorrent = nil } }), titleVisibility: .visible) {
            Button("Remover torrent", role: .destructive) { if let t = removeTorrent { store.action("remove", torrent: t) }; removeTorrent = nil }
            Button("Cancelar", role: .cancel) { removeTorrent = nil }
        } message: { Text("Os arquivos de \(removeTorrent?.name ?? "este torrent") serão mantidos na pasta de destino.") }
        .dropDestination(for: URL.self) { urls, _ in
            guard store.ready, let url = urls.first, url.pathExtension.lowercased() == "torrent" || url.scheme == "magnet" else { return false }
            store.openSource(url); return true
        }
    }
    private var library: some View {
        Group {
            if store.filtered.isEmpty {
                VStack(spacing: 16) {
                    ZStack {
                        Circle().fill(Color.tide.opacity(0.06)).frame(width: 142, height: 142).oceanGlass(radius: 71)
                        Circle().stroke(Color.tide.opacity(0.08), lineWidth: 1).frame(width: 112, height: 112)
                        Image(systemName: store.torrents.isEmpty ? "arrow.down.to.line.compact" : "magnifyingglass")
                            .font(.system(size: 38, weight: .light)).foregroundStyle(Color.tide).shadow(color: .tide.opacity(0.5), radius: 18)
                    }
                    Text(store.torrents.isEmpty ? "Espaço para o que vem a seguir" : "Nenhum torrent por aqui")
                        .font(.system(size: 20, weight: .medium, design: .rounded))
                    Text(store.torrents.isEmpty ? "Cole um magnet link ou arraste um arquivo .torrent.\nVocê escolhe os arquivos. O TorrentCapital cuida da transferência." : "Escolha outro filtro ou ajuste a busca.")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(5)
                    if store.torrents.isEmpty {
                        Button("Adicionar meu primeiro torrent") { store.source = ""; store.showAdd = true }
                            .buttonStyle(.bordered).controlSize(.large).padding(.top, 5).disabled(!store.ready)
                    }
                }.padding(30).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $store.selected) {
                    ForEach(store.filtered) { torrent in
                        TorrentRow(torrent: torrent).tag(torrent.id)
                            .contextMenu {
                                Button(torrent.paused || torrent.status == "error" ? "Retomar" : "Pausar") { store.action(torrent.paused || torrent.status == "error" ? "resume" : "pause", torrent: torrent) }
                                Button("Mostrar no Finder") { store.reveal(torrent) }
                                Divider()
                                Button("Subir na fila") { store.action("move", torrent: torrent, extra: ["delta": -1]) }.disabled(torrent.position == 0)
                                Button("Descer na fila") { store.action("move", torrent: torrent, extra: ["delta": 1]) }.disabled(torrent.position == store.torrents.count - 1)
                                Divider()
                                Button("Remover da biblioteca…", role: .destructive) { removeTorrent = torrent }
                            }
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                    }
                }.listStyle(.plain).scrollContentBackground(.hidden)
            }
        }
    }
}
struct MetricCard: View {
    let title: String; let value: String; let symbol: String; let color: Color
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(color)
                .frame(width: 38, height: 38).background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.system(size: 20, weight: .medium, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }.padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .oceanGlass()
    }
}
struct TorrentRow: View {
    @EnvironmentObject private var store: Store
    let torrent: Torrent
    var color: Color { torrent.status == "error" ? .red : torrent.paused ? .secondary : .tide }
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: torrent.finished ? "checkmark.seal" : "arrow.down.document")
                .font(.system(size: 25, weight: .light)).foregroundStyle(color)
                .frame(width: 42, height: 50).background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(torrent.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer()
                    Text(torrent.fraction, format: .percent.precision(.fractionLength(0))).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                ProgressView(value: torrent.fraction).tint(color)
                HStack(spacing: 8) {
                    Text(torrent.label).foregroundStyle(color)
                    Text("·").foregroundStyle(.tertiary)
                    Text("\(bytes(torrent.progress)) de \(bytes(torrent.total))").foregroundStyle(.secondary)
                    Spacer(minLength: 2)
                    if torrent.download_speed > 0 { Text("↓ \(speed(torrent.download_speed))").foregroundStyle(.secondary) }
                }.font(.caption).lineLimit(1)
            }
            Button { store.action(torrent.paused || torrent.status == "error" ? "resume" : "pause", torrent: torrent) } label: {
                Image(systemName: torrent.paused || torrent.status == "error" ? "play.fill" : "pause.fill").frame(width: 28, height: 28)
            }.buttonStyle(.borderless).foregroundStyle(.secondary)
                .help(torrent.paused ? "Retomar" : "Pausar").disabled(store.busy.contains(torrent.id))
        }.padding(16).oceanGlass(radius: 16).contentShape(Rectangle())
    }
}
