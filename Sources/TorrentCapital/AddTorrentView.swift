import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct AddTorrentView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let initialSource: String
    @State private var source = ""
    @State private var destination = ""
    @State private var preview: Preview?
    @State private var selected: Set<Int> = []
    @State private var paused = false
    @State private var loading = false
    @State private var adding = false
    @State private var error: String?
    @State private var generation = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 13) {
                BrandMark(size: 44)
                VStack(alignment: .leading, spacing: 5) {
                    Text(preview == nil ? "Adicionar torrent" : "Tudo pronto para começar").font(.title2.weight(.semibold))
                    Text(preview == nil ? "Um link, seus arquivos, seu destino." : "Escolha o que você quer baixar.").foregroundStyle(.secondary)
                }
            }
            if let preview {
                Text(preview.name).font(.headline).lineLimit(2)
                FileChecklist(files: preview.files, selected: $selected).frame(height: 210)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Magnet link ou arquivo .torrent").font(.callout.weight(.medium))
                    TextField("magnet:?xt=urn:btih:…", text: $source).textFieldStyle(.roundedBorder).disabled(loading)
                    HStack {
                        Button { if let text = NSPasteboard.general.string(forType: .string) { source = text } } label: { Label("Colar link", systemImage: "doc.on.clipboard") }.disabled(loading)
                        Button("Escolher arquivo…") {
                            let panel = NSOpenPanel()
                            panel.allowedContentTypes = [UTType(filenameExtension: "torrent") ?? .data]
                            if panel.runModal() == .OK, let url = panel.url { source = url.path }
                        }.disabled(loading)
                        Spacer()
                    }.controlSize(.small)
                }
                if loading {
                    HStack(spacing: 12) {
                        ProgressView().controlSize(.small)
                        Text("Buscando metadados… magnets podem levar até 90 segundos.").font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical, 8)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Salvar em").font(.callout.weight(.medium))
                HStack {
                    Image(systemName: "folder").foregroundStyle(Color.tide)
                    Text(destination).lineLimit(1).truncationMode(.middle).font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Escolher…") { if let folder = chooseFolder(current: destination) { destination = folder } }.disabled(adding)
                }.padding(11).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            }
            if preview != nil { Toggle("Adicionar pausado", isOn: $paused).toggleStyle(.checkbox).disabled(adding) }
            if let error { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            Divider()
            HStack {
                if preview != nil { Button("Voltar") { preview = nil; error = nil }.disabled(adding) }
                Spacer()
                Button("Cancelar") { generation = UUID(); dismiss() }.keyboardShortcut(.cancelAction).disabled(adding)
                Button(preview == nil ? "Continuar" : (adding ? "Adicionando…" : "Adicionar à biblioteca")) {
                    if let preview { add(preview) } else { inspect() }
                }.buttonStyle(.borderedProminent).tint(.tide).keyboardShortcut(.defaultAction)
                    .disabled(!store.ready || loading || adding || (preview == nil ? source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : selected.isEmpty))
            }
        }.padding(28).frame(width: 590)
            .onAppear { source = initialSource; destination = store.settings.destination }
            .onDisappear { generation = UUID() }
            .interactiveDismissDisabled(adding)
    }
    private func inspect() {
        loading = true; error = nil
        let token = UUID(); generation = token
        Task {
            do {
                let result = try await store.inspect(source)
                guard token == generation else { return }
                preview = result; selected = Set(result.files.map(\.id)); loading = false
            } catch {
                guard token == generation else { return }
                self.error = error.localizedDescription; loading = false
            }
        }
    }
    private func add(_ preview: Preview) {
        adding = true; error = nil
        Task {
            do { try await store.add(preview, files: selected, destination: destination, paused: paused); dismiss() }
            catch { self.error = error.localizedDescription; adding = false }
        }
    }
}
