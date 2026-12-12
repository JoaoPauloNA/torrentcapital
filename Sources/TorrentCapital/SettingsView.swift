import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @ObservedObject private var updates = Updates.shared
    @State private var draft = EngineSettings(destination: "")
    @State private var download = "0"
    @State private var upload = "0"
    @State private var error: String?
    @State private var saved = false
    @State private var saving = false
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Preferências").font(.title2.weight(.semibold))
            Form {
                Section("Downloads") {
                    LabeledContent("Pasta padrão") {
                        Text(draft.destination).lineLimit(1).truncationMode(.middle).frame(maxWidth: 220)
                        Button("Escolher…") { if let path = chooseFolder(current: draft.destination) { draft.destination = path; saved = false } }
                    }
                    Stepper("Downloads simultâneos: \(draft.max_active)", value: $draft.max_active, in: 1...20)
                }
                Section("Velocidade") {
                    TextField("Download (KiB/s)", text: $download)
                    TextField("Upload (KiB/s)", text: $upload)
                    Text("0 = ilimitado. Limites ativos começam em 32 KiB/s. Aplicados a todas as transferências.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Atualizações") {
                    Toggle("Buscar novas versões automaticamente", isOn: $updates.automaticChecks)
                    Toggle("Baixar atualizações automaticamente", isOn: $updates.automaticDownloads)
                    CheckForUpdates()
                }
                Section {
                    Text("Torrents concluídos continuam compartilhando até serem pausados. A sessão é restaurada ao abrir o app.").font(.caption).foregroundStyle(.secondary)
                }
            }.formStyle(.grouped)
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Text(saved ? "Preferências salvas." : "").font(.caption).foregroundStyle(Color.tide)
                Spacer()
                Button(saving ? "Salvando…" : "Salvar preferências", action: save).buttonStyle(.borderedProminent).tint(.tide).disabled(saving || !store.ready)
            }
        }.padding(24).frame(width: 540, height: 600)
            .onAppear { draft = store.settings; download = String(draft.download_kib); upload = String(draft.upload_kib) }
            .onChange(of: download) { _, _ in saved = false }
            .onChange(of: upload) { _, _ in saved = false }
            .onChange(of: draft) { _, _ in saved = false }
    }
    private func save() {
        guard let down = UInt32(download), let up = UInt32(upload) else { error = "Informe limites inteiros positivos ou zero."; return }
        draft.download_kib = down; draft.upload_kib = up; saving = true; error = nil
        Task {
            do { try await store.saveSettings(draft); saved = true }
            catch { self.error = error.localizedDescription }
            saving = false
        }
    }
}
