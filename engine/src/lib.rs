//! TorrentCapital's in-process C ABI. JSON envelopes own their allocation until torrentcapital_free.
use anyhow::{Context, Result, bail, ensure};
use librqbit::{
    AddTorrent, AddTorrentOptions, AddTorrentResponse, Session, SessionOptions, api::Api,
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::{HashMap, HashSet},
    ffi::{CStr, CString, c_char},
    num::NonZeroU32,
    path::{Path, PathBuf},
    sync::{Arc, OnceLock},
    time::Duration,
};
use tokio::{runtime::Runtime, sync::Mutex};

#[derive(Clone, Serialize, Deserialize)]
struct Settings {
    destination: String,
    max_active: usize,
    download_kib: u32,
    upload_kib: u32,
}
impl Settings {
    fn validate(&self) -> Result<()> {
        ensure!(
            (1..=20).contains(&self.max_active),
            "Use entre 1 e 20 downloads simultâneos."
        );
        for limit in [self.download_kib, self.upload_kib] {
            ensure!(
                limit == 0 || (32..=4_194_303).contains(&limit),
                "O limite deve ser zero (ilimitado) ou entre 32 e 4194303 KiB/s."
            );
        }
        ensure!(
            Path::new(&self.destination).is_absolute(),
            "Escolha uma pasta de destino absoluta."
        );
        Ok(())
    }
}
#[derive(Clone, Serialize, Deserialize)]
struct Record {
    hash: String,
    name: String,
    destination: String,
    files: Vec<usize>,
    paused: bool,
    /// Server mode: download finished, torrent left the session, files stay on disk.
    #[serde(default)]
    done: bool,
    #[serde(default)]
    total: u64,
}
#[derive(Clone, Serialize, Deserialize)]
struct Manifest {
    version: u32,
    settings: Settings,
    torrents: Vec<Record>,
}
struct State {
    manifest: Manifest,
    ids: HashMap<String, usize>,
    errors: HashMap<String, String>,
}
struct Core {
    session: Arc<Session>,
    api: Api,
    root: PathBuf,
    /// Server mode: download only. No listener, no upload, torrent leaves the session when done.
    server: bool,
    state: Mutex<State>,
}

fn save(root: &Path, manifest: &Manifest) -> Result<()> {
    let tmp = root.join("session.json.tmp");
    let bytes = serde_json::to_vec_pretty(manifest)?;
    {
        use std::io::Write;
        let mut file = std::fs::File::create(&tmp)?;
        file.write_all(&bytes)?;
        file.sync_all()?;
    }
    std::fs::rename(tmp, root.join("session.json")).context("Não foi possível salvar a sessão")?;
    Ok(())
}
fn validate_hash(hash: &str) -> Result<()> {
    ensure!(
        hash.len() == 40 && hash.bytes().all(|c| c.is_ascii_hexdigit()),
        "Identificador de torrent inválido."
    );
    Ok(())
}
fn source(input: &str) -> Result<AddTorrent<'static>> {
    if input.starts_with("magnet:?") {
        Ok(AddTorrent::from_url(input.to_owned()))
    } else {
        let path = Path::new(input);
        ensure!(
            path.is_absolute()
                && path
                    .extension()
                    .is_some_and(|x| x.eq_ignore_ascii_case("torrent")),
            "Use um magnet link ou arquivo .torrent."
        );
        ensure!(
            std::fs::metadata(path)?.len() <= 32 * 1024 * 1024,
            "Arquivo .torrent maior que 32 MiB."
        );
        Ok(AddTorrent::from_bytes(std::fs::read(path)?))
    }
}
#[cfg(feature = "server")]
pub mod server;

#[cfg(feature = "server")]
fn source_bytes(bytes: Vec<u8>) -> Result<AddTorrent<'static>> {
    ensure!(
        !bytes.is_empty() && bytes.len() <= 32 * 1024 * 1024,
        "Arquivo .torrent vazio ou maior que 32 MiB."
    );
    ensure!(
        bytes[0] == b'd',
        "O conteúdo não parece um arquivo .torrent."
    );
    Ok(AddTorrent::from_bytes(bytes))
}
impl Core {
    async fn open(
        root: PathBuf,
        destination: String,
        offline: bool,
        server: bool,
    ) -> Result<Arc<Self>> {
        std::fs::create_dir_all(root.join("metadata"))?;
        let manifest = match std::fs::read(root.join("session.json")) {
            Ok(bytes) => serde_json::from_slice::<Manifest>(&bytes)
                .context("Sessão inválida; o arquivo original foi preservado")?,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Manifest {
                version: 1,
                settings: Settings {
                    destination: destination.clone(),
                    max_active: 3,
                    download_kib: 0,
                    upload_kib: 0,
                },
                torrents: vec![],
            },
            Err(e) => return Err(e.into()),
        };
        ensure!(manifest.version == 1, "Versão de sessão não suportada.");
        manifest.settings.validate()?;
        let options = SessionOptions {
            dht: if offline {
                None
            } else {
                Some(librqbit::DhtSessionConfig {
                    persistence: None,
                    ..Default::default()
                })
            },
            disable_trackers: offline,
            disable_local_service_discovery: offline,
            listen: if offline || server {
                None
            } else {
                Some(librqbit::ListenerOptions::default())
            },
            #[cfg(feature = "server")]
            disable_upload: server,
            peer_limit: Some(40),
            concurrent_init_limit: Some(2),
            runtime_worker_threads: Some(2),
            client_name_and_version: Some("TorrentCapital/0.1.0".into()),
            ..Default::default()
        };
        let session = Session::new_with_opts(PathBuf::from(destination), options).await?;
        let core = Arc::new(Self {
            api: Api::new(session.clone(), None),
            session,
            root,
            server,
            state: Mutex::new(State {
                manifest,
                ids: HashMap::new(),
                errors: HashMap::new(),
            }),
        });
        {
            let mut state = core.state.lock().await;
            core.apply_limits(&state.manifest.settings);
            for record in state.manifest.torrents.clone() {
                if record.done {
                    continue;
                }
                match core.restore(&record).await {
                    Ok(id) => {
                        state.ids.insert(record.hash.clone(), id);
                    }
                    Err(e) => {
                        state.errors.insert(record.hash, format!("{e:#}"));
                    }
                }
            }
            save(&core.root, &state.manifest)?;
        }
        let weak = Arc::downgrade(&core);
        tokio::spawn(async move {
            loop {
                tokio::time::sleep(Duration::from_secs(1)).await;
                let Some(core) = weak.upgrade() else { break };
                let mut state = core.state.lock().await;
                core.schedule(&mut state).await;
            }
        });
        Ok(core)
    }
    fn metadata_path(&self, hash: &str) -> Result<PathBuf> {
        validate_hash(hash)?;
        Ok(self.root.join("metadata").join(format!("{hash}.torrent")))
    }
    fn apply_limits(&self, s: &Settings) {
        self.session
            .ratelimits
            .set_download_bps(NonZeroU32::new(s.download_kib * 1024));
        self.session
            .ratelimits
            .set_upload_bps(NonZeroU32::new(s.upload_kib * 1024));
    }
    async fn restore(&self, record: &Record) -> Result<usize> {
        ensure!(
            Path::new(&record.destination).is_dir(),
            "Pasta de destino indisponível: {}",
            record.destination
        );
        let bytes = std::fs::read(self.metadata_path(&record.hash)?)?;
        let response = self
            .session
            .add_torrent(
                AddTorrent::from_bytes(bytes),
                Some(AddTorrentOptions {
                    paused: true,
                    overwrite: true,
                    output_folder: Some(record.destination.clone()),
                    only_files: Some(record.files.clone()),
                    ..Default::default()
                }),
            )
            .await?;
        match response {
            AddTorrentResponse::Added(id, _) | AddTorrentResponse::AlreadyManaged(id, _) => Ok(id),
            _ => bail!("Não foi possível restaurar o torrent."),
        }
    }
    async fn schedule(&self, state: &mut State) {
        let mut active = 0;
        let mut finished: Vec<(String, u64)> = Vec::new();
        for record in &state.manifest.torrents {
            let Some(&id) = state.ids.get(&record.hash) else {
                continue;
            };
            let Some(handle) = self.session.get(id.into()) else {
                continue;
            };
            let stats = handle.stats();
            let status = stats.state.to_string();
            if status == "error" {
                continue;
            }
            if self.server && stats.finished {
                finished.push((record.hash.clone(), stats.total_bytes));
                continue;
            }
            let run =
                !record.paused && (stats.finished || active < state.manifest.settings.max_active);
            if run && !stats.finished {
                active += 1;
            }
            // Initializing is already paused on entry; wait for piece verification before changing it.
            let result = if run && status == "paused" {
                self.session.unpause(&handle).await
            } else if !run && status == "live" {
                self.session.pause(&handle).await
            } else {
                continue;
            };
            match result {
                Ok(()) => {
                    state.errors.remove(&record.hash);
                }
                Err(e) => {
                    state.errors.insert(record.hash.clone(), format!("{e:#}"));
                }
            }
        }
        if !finished.is_empty() {
            let mut updated = state.manifest.clone();
            let mut changed = Vec::new();
            for (hash, total) in &finished {
                if let Some(id) = state.ids.get(hash) {
                    // delete(.., false) leaves every downloaded file on disk.
                    if let Err(e) = self.session.delete((*id).into(), false).await {
                        state.errors.insert(hash.clone(), format!("{e:#}"));
                        continue;
                    }
                }
                if let Some(record) = updated.torrents.iter_mut().find(|r| &r.hash == hash) {
                    record.done = true;
                    record.total = *total;
                    changed.push(hash.clone());
                }
            }
            for hash in &changed {
                state.ids.remove(hash);
            }
            if !changed.is_empty() {
                match save(&self.root, &updated) {
                    Ok(()) => state.manifest = updated,
                    Err(e) => {
                        for hash in &changed {
                            state.errors.insert(hash.clone(), format!("{e:#}"));
                        }
                    }
                }
            }
        }
    }
    async fn inspect(&self, input: &str) -> Result<Value> {
        self.inspect_source(source(input)?).await
    }
    async fn inspect_source(&self, add: AddTorrent<'static>) -> Result<Value> {
        let response = tokio::time::timeout(
            Duration::from_secs(90),
            self.session.add_torrent(
                add,
                Some(AddTorrentOptions {
                    list_only: true,
                    ..Default::default()
                }),
            ),
        )
        .await
        .context(
            "Sem metadados após 90 segundos. Verifique os peers ou use um arquivo .torrent.",
        )??;
        match response {
            AddTorrentResponse::ListOnly(preview) => {
                let hash = preview.info_hash.as_string();
                let files: Vec<Value> = preview.info.iter_file_details().enumerate().map(|(id, f)| json!({"id": id, "name": f.filename.to_string(), "length": f.len, "included": true})).collect();
                std::fs::write(self.metadata_path(&hash)?, &preview.torrent_bytes)?;
                Ok(
                    json!({"hash": hash, "name": preview.info.name().map(|n| n.into_owned()).unwrap_or_else(|| "Torrent".into()), "files": files}),
                )
            }
            _ => bail!("Este torrent já está na biblioteca."),
        }
    }
    async fn snapshot(&self) -> Result<Value> {
        let state = self.state.lock().await;
        let mut torrents = Vec::new();
        for (position, record) in state.manifest.torrents.iter().enumerate() {
            let mut item = json!({"hash": record.hash, "name": record.name, "destination": record.destination, "paused": record.paused, "position": position, "status": "error", "files": [], "error": state.errors.get(&record.hash), "progress": 0, "total": 0, "uploaded": 0, "download_speed": 0, "upload_speed": 0, "peers": 0, "finished": false});
            if record.done {
                item["status"] = json!("completed");
                item["finished"] = json!(true);
                item["progress"] = json!(record.total);
                item["total"] = json!(record.total);
                torrents.push(item);
                continue;
            }
            if let Some(handle) = state
                .ids
                .get(&record.hash)
                .and_then(|id| self.session.get((*id).into()))
            {
                let stats = handle.stats();
                let raw = serde_json::to_value(&stats)?;
                let status = stats.state.to_string();
                item["status"] = json!(if status == "error" {
                    "error"
                } else if status == "initializing" {
                    "checking"
                } else if record.paused {
                    "paused"
                } else if status == "paused" {
                    "queued"
                } else if stats.finished {
                    "seeding"
                } else {
                    "downloading"
                });
                item["progress"] = json!(stats.progress_bytes);
                item["total"] = json!(stats.total_bytes);
                item["uploaded"] = json!(stats.uploaded_bytes);
                item["finished"] = json!(stats.finished);
                if stats.error.is_some() {
                    item["error"] = json!(stats.error);
                }
                if let Some(live) = stats.live {
                    item["download_speed"] = json!(live.download_speed.as_bytes());
                    item["upload_speed"] = json!(live.upload_speed.as_bytes());
                    item["peers"] = raw
                        .pointer("/live/snapshot/peer_stats/live")
                        .cloned()
                        .unwrap_or(json!(0));
                    item["eta"] = raw
                        .pointer("/live/time_remaining/human_readable")
                        .cloned()
                        .unwrap_or(Value::Null);
                }
                if let Some(id) = state.ids.get(&record.hash) {
                    if let Ok(details) = self.api.api_torrent_details((*id).into()) {
                        item["files"] = json!(details.files.unwrap_or_default().into_iter().enumerate().map(|(index, f)| json!({"id": index, "name": f.name, "length": f.length, "included": f.included, "progress": stats.file_progress.get(index).copied().unwrap_or(0)})).collect::<Vec<_>>());
                    }
                }
            }
            torrents.push(item);
        }
        Ok(json!({"torrents": torrents, "settings": state.manifest.settings}))
    }
    async fn command(&self, request: Value) -> Result<Value> {
        let op = request["op"].as_str().context("Operação ausente")?;
        if op == "snapshot" {
            return self.snapshot().await;
        }
        if op == "inspect" {
            return self
                .inspect(request["source"].as_str().context("Origem ausente")?)
                .await;
        }
        if op == "stop" {
            let state = self.state.lock().await;
            save(&self.root, &state.manifest)?;
            self.session.stop().await;
            return Ok(json!({}));
        }
        let mut state = self.state.lock().await;
        if op == "settings" {
            let settings: Settings = serde_json::from_value(request["settings"].clone())?;
            settings.validate()?;
            ensure!(
                Path::new(&settings.destination).is_dir(),
                "A pasta escolhida está indisponível."
            );
            let mut updated = state.manifest.clone();
            updated.settings = settings;
            save(&self.root, &updated)?;
            self.apply_limits(&updated.settings);
            state.manifest = updated;
        } else if op == "add" {
            let hash = request["hash"].as_str().context("Hash ausente")?;
            ensure!(
                !state.manifest.torrents.iter().any(|r| r.hash == hash),
                "Este torrent já está na biblioteca."
            );
            let files: Vec<usize> = serde_json::from_value(request["files"].clone())?;
            ensure!(!files.is_empty(), "Selecione pelo menos um arquivo.");
            let destination = request["destination"].as_str().context("Destino ausente")?;
            ensure!(
                Path::new(destination).is_absolute() && Path::new(destination).is_dir(),
                "Escolha uma pasta de destino disponível."
            );
            let bytes = std::fs::read(self.metadata_path(hash)?)?;
            // Recheck file indices against cached metadata before handing them to the engine.
            let preview = self
                .session
                .add_torrent(
                    AddTorrent::from_bytes(bytes.clone()),
                    Some(AddTorrentOptions {
                        list_only: true,
                        ..Default::default()
                    }),
                )
                .await?;
            let AddTorrentResponse::ListOnly(preview) = preview else {
                bail!("Torrent já adicionado")
            };
            let count = preview.info.iter_file_details().count();
            ensure!(
                files.iter().all(|i| *i < count),
                "Seleção de arquivos inválida."
            );
            let name = preview
                .info
                .name()
                .map(|n| n.into_owned())
                .unwrap_or_else(|| hash.into());
            let destination = if count > 1 {
                let safe_name: String = name
                    .chars()
                    .map(|c| {
                        if c == '/' || c == '\\' || c == ':' || c.is_control() {
                            '_'
                        } else {
                            c
                        }
                    })
                    .collect();
                ensure!(
                    !safe_name.is_empty() && safe_name != "." && safe_name != "..",
                    "Nome de pasta inválido."
                );
                let folder = Path::new(destination).join(safe_name);
                std::fs::create_dir_all(&folder)?;
                folder.to_string_lossy().into_owned()
            } else {
                destination.to_owned()
            };
            let response = self
                .session
                .add_torrent(
                    AddTorrent::from_bytes(bytes),
                    Some(AddTorrentOptions {
                        paused: true,
                        overwrite: false,
                        output_folder: Some(destination.clone()),
                        only_files: Some(files.clone()),
                        ..Default::default()
                    }),
                )
                .await?;
            let AddTorrentResponse::Added(id, _) = response else {
                bail!("Torrent já adicionado")
            };
            let mut updated = state.manifest.clone();
            updated.torrents.push(Record {
                hash: hash.into(),
                name,
                destination: destination.into(),
                files,
                paused: request["paused"].as_bool().unwrap_or(false),
                done: false,
                total: 0,
            });
            if let Err(e) = save(&self.root, &updated) {
                self.session.delete(id.into(), false).await?;
                return Err(e);
            }
            state.manifest = updated;
            state.ids.insert(hash.into(), id);
        } else {
            let hash = request["hash"].as_str().context("Torrent ausente")?;
            let index = state
                .manifest
                .torrents
                .iter()
                .position(|r| r.hash == hash)
                .context("Torrent não encontrado")?;
            ensure!(
                !state.manifest.torrents[index].done || matches!(op, "remove" | "move"),
                "Este torrent já foi concluído."
            );
            let mut updated = state.manifest.clone();
            match op {
                "pause" => updated.torrents[index].paused = true,
                "resume" => {
                    if !state.ids.contains_key(hash) {
                        let id = self.restore(&updated.torrents[index]).await?;
                        state.ids.insert(hash.into(), id);
                    }
                    if let Some(handle) = state
                        .ids
                        .get(hash)
                        .and_then(|id| self.session.get((*id).into()))
                    {
                        if handle.stats().state.to_string() == "error" {
                            self.session.pause(&handle).await?;
                        }
                    }
                    updated.torrents[index].paused = false;
                    state.errors.remove(hash);
                }
                "move" => {
                    let delta = request["delta"].as_i64().unwrap_or(0).clamp(-1, 1);
                    let target =
                        (index as i64 + delta).clamp(0, updated.torrents.len() as i64 - 1) as usize;
                    updated.torrents.swap(index, target);
                }
                "files" => {
                    let files: Vec<usize> = serde_json::from_value(request["files"].clone())?;
                    ensure!(!files.is_empty(), "Selecione pelo menos um arquivo.");
                    let id = *state.ids.get(hash).context("Torrent indisponível")?;
                    let details = self.api.api_torrent_details(id.into())?;
                    let count = details.files.unwrap_or_default().len();
                    ensure!(
                        files.iter().all(|i| *i < count),
                        "Seleção de arquivos inválida."
                    );
                    self.api
                        .api_torrent_action_update_only_files(
                            id.into(),
                            &files.iter().copied().collect::<HashSet<_>>(),
                        )
                        .await?;
                    updated.torrents[index].files = files;
                }
                "remove" => {
                    // Removal always preserves downloaded files; no destructive filesystem command in this ABI.
                    if let Some(id) = state.ids.get(hash) {
                        self.session.delete((*id).into(), false).await?;
                    }
                    updated.torrents.remove(index);
                    state.ids.remove(hash);
                    state.errors.remove(hash);
                }
                _ => bail!("Operação desconhecida: {op}"),
            }
            save(&self.root, &updated)?;
            state.manifest = updated;
        }
        self.schedule(&mut state).await;
        Ok(json!({}))
    }
}
static RUNTIME: OnceLock<Runtime> = OnceLock::new();
static CORE: OnceLock<Arc<Core>> = OnceLock::new();
static INIT: Mutex<()> = Mutex::const_new(());
async fn dispatch(request: Value) -> Result<Value> {
    if request["op"] == "init" {
        let _guard = INIT.lock().await;
        if let Ok(filter) = std::env::var("TORRENTCAPITAL_LOG") {
            let _ = tracing_subscriber::fmt()
                .with_env_filter(filter)
                .with_writer(std::io::stderr)
                .try_init();
        }
        if CORE.get().is_none() {
            let root = request["root"]
                .as_str()
                .context("Pasta da sessão ausente")?;
            let destination = request["destination"]
                .as_str()
                .context("Pasta de downloads ausente")?;
            let core = Core::open(root.into(), destination.into(), false, false).await?;
            CORE.set(core)
                .map_err(|_| anyhow::anyhow!("Sessão já inicializada"))?;
        }
        return CORE.get().unwrap().snapshot().await;
    }
    CORE.get()
        .context("Motor ainda não iniciado")?
        .command(request)
        .await
}
/// # Safety
/// `input` must point to a valid, NUL-terminated UTF-8 string until this call returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn torrentcapital_call(input: *const c_char) -> *mut c_char {
    let result = std::panic::catch_unwind(|| -> Result<Value> {
        ensure!(!input.is_null(), "Requisição nula");
        let input = unsafe { CStr::from_ptr(input) }.to_str()?;
        let request = serde_json::from_str(input)?;
        let runtime = RUNTIME.get_or_init(|| {
            tokio::runtime::Builder::new_multi_thread()
                .worker_threads(2)
                .enable_all()
                .build()
                .expect("Tokio runtime")
        });
        runtime.block_on(dispatch(request))
    });
    let response = match result {
        Ok(Ok(data)) => json!({"ok": true, "data": data}),
        Ok(Err(e)) => json!({"ok": false, "error": format!("{e:#}")}),
        Err(_) => json!({"ok": false, "error": "Falha interna no motor de torrents."}),
    };
    CString::new(response.to_string()).unwrap().into_raw()
}
/// # Safety
/// `value` must be a pointer returned by torrentcapital_call, and must be freed exactly once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn torrentcapital_free(value: *mut c_char) {
    if !value.is_null() {
        drop(unsafe { CString::from_raw(value) });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rejects_unsafe_inputs_and_limits() {
        assert!(source("https://example.com/a.torrent").is_err());
        assert!(validate_hash("../../session.json").is_err());
        let mut s = Settings {
            destination: "/tmp".into(),
            max_active: 3,
            download_kib: 0,
            upload_kib: 32,
        };
        assert!(s.validate().is_ok());
        s.download_kib = u32::MAX;
        assert!(s.validate().is_err());
        s.download_kib = 1;
        assert!(s.validate().is_err());
        s.download_kib = 0;
        s.max_active = 0;
        assert!(s.validate().is_err());
    }
    #[test]
    fn ffi_reports_malformed_json_and_frees_response() {
        unsafe {
            let input = CString::new("{broken").unwrap();
            let result = torrentcapital_call(input.as_ptr());
            let value: Value =
                serde_json::from_str(CStr::from_ptr(result).to_str().unwrap()).unwrap();
            assert_eq!(value["ok"], false);
            torrentcapital_free(result);
            let result = torrentcapital_call(std::ptr::null());
            assert!(!result.is_null());
            torrentcapital_free(result);
        }
    }
}
