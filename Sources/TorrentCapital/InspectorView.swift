import SwiftUI

struct InspectorView: View {
    @EnvironmentObject private var store: Store
    let torrent: Torrent
    let remove: () -> Void
    @State private var editingFiles = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack { Text("Detalhes").font(.headline); Spacer(); Image(systemName: "info.circle").foregroundStyle(.tertiary) }
                VStack(alignment: .leading, spacing: 10) {
                    Text(torrent.name).font(.system(size: 17, weight: .semibold, design: .rounded)).textSelection(.enabled)
                    Label(torrent.label, systemImage: torrent.finished ? "checkmark.circle.fill" : "circle.dotted")
                        .font(.caption).foregroundStyle(torrent.status == "error" ? Color.red : .tide)
                }
                if let error = torrent.error {
                    Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled).padding(10).background(.red.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                }
                Divider()
                VStack(spacing: 13) {
                    detail("Tamanho", bytes(torrent.total))
                    detail("Baixado", bytes(torrent.progress))
                    detail("Enviado", bytes(torrent.uploaded))
                    detail("Download", speed(torrent.download_speed))
                    detail("Upload", speed(torrent.upload_speed))
                    detail("Peers", "\(torrent.peers)")
                    detail("Proporção", torrent.ratio)
                    detail("Tempo restante", torrent.eta ?? "—")
                }
                Divider()
                VStack(alignment: .leading, spacing: 9) {
                    Text("Pasta de destino").font(.caption).foregroundStyle(.secondary)
                    Text(torrent.destination).font(.caption).textSelection(.enabled).lineLimit(3).truncationMode(.middle)
                    Button { store.reveal(torrent) } label: { Label("Mostrar no Finder", systemImage: "folder") }.buttonStyle(.borderless)
                }
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Arquivos").font(.headline)
                        Spacer()
                        Button("Selecionar…") { editingFiles = true }.buttonStyle(.borderless).disabled(torrent.files.isEmpty)
                    }
                    ForEach(torrent.files.prefix(20)) { file in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: file.included ? "checkmark.circle.fill" : "circle").foregroundStyle(file.included ? Color.tide : .secondary)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(file.name).lineLimit(2).truncationMode(.middle)
                                Text(bytes(file.length)).foregroundStyle(.secondary)
                            }
                        }.font(.caption)
                    }
                    if torrent.files.count > 20 { Text("Mais \(torrent.files.count - 20) arquivos na seleção…").font(.caption).foregroundStyle(.secondary) }
                }
                Divider()
                HStack {
                    Button { store.action("move", torrent: torrent, extra: ["delta": -1]) } label: { Label("Subir", systemImage: "arrow.up") }.disabled(torrent.position == 0)
                    Button { store.action("move", torrent: torrent, extra: ["delta": 1]) } label: { Label("Descer", systemImage: "arrow.down") }.disabled(torrent.position == store.torrents.count - 1)
                }.controlSize(.small)
                Text(torrent.hash).font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary).textSelection(.enabled)
                Button("Remover da biblioteca…", role: .destructive, action: remove).buttonStyle(.borderless)
            }.padding(22)
        }
        .background(.ultraThinMaterial)
        .sheet(isPresented: $editingFiles) { FileSelectionView(torrent: torrent).environmentObject(store) }
    }
    private func detail(_ label: String, _ value: String) -> some View {
        HStack { Text(label).foregroundStyle(.secondary); Spacer(); Text(value).monospacedDigit() }.font(.caption)
    }
}

struct FileSelectionView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let torrent: Torrent
    @State private var selected: Set<Int> = []
    @State private var saving = false
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Arquivos para baixar").font(.title2.weight(.semibold))
            Text(torrent.name).foregroundStyle(.secondary).lineLimit(1)
            FileChecklist(files: torrent.files, selected: $selected)
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Text("\(selected.count) selecionados").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction).disabled(saving)
                Button(saving ? "Salvando…" : "Salvar seleção") {
                    saving = true
                    Task {
                        do {
                            let _: Empty = try await Engine.shared.request(["op": "files", "hash": torrent.hash, "files": selected.sorted()])
                            await store.refresh(); dismiss()
                        } catch { self.error = error.localizedDescription; saving = false }
                    }
                }.buttonStyle(.borderedProminent).disabled(selected.isEmpty || saving)
            }
        }.padding(24).frame(width: 560, height: 440)
            .onAppear { selected = Set(torrent.files.filter(\.included).map(\.id)) }
            .interactiveDismissDisabled(saving)
    }
}
struct FileChecklist: View {
    let files: [TorrentFile]
    @Binding var selected: Set<Int>
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button("Todos") { selected = Set(files.map(\.id)) }
                Button("Nenhum") { selected = [] }
                Spacer()
                Text(bytes(files.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.length })).foregroundStyle(.secondary)
            }.font(.caption).buttonStyle(.borderless)
            List(files) { file in
                Toggle(isOn: Binding(get: { selected.contains(file.id) }, set: { if $0 { selected.insert(file.id) } else { selected.remove(file.id) } })) {
                    HStack {
                        Text(file.name).lineLimit(2).truncationMode(.middle)
                        Spacer()
                        Text(bytes(file.length)).foregroundStyle(.secondary).font(.caption)
                    }
                }.toggleStyle(.checkbox).padding(.vertical, 3)
            }.listStyle(.bordered)
        }
    }
}
