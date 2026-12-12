//! torrentcapitald: HTTP/JSON API over the same `Core` used by the macOS app.
//! Download only: no listener, no upload, finished torrents leave the session (files stay on disk).
use super::{Core, Settings, source_bytes};
use anyhow::{Context, Result, bail, ensure};
use axum::{
    Router,
    body::Bytes,
    extract::{DefaultBodyLimit, Path, Request, State},
    http::{HeaderMap, StatusCode, header},
    middleware::{self, Next},
    response::{IntoResponse, Response},
    routing::{get, post},
};
use serde_json::{Value, json};
use std::{net::SocketAddr, path::PathBuf, sync::Arc};

const MAX_BODY: usize = 40 * 1024 * 1024;

struct Config {
    listen: SocketAddr,
    token: String,
    downloads: PathBuf,
    state_dir: PathBuf,
}

#[derive(Clone)]
struct App {
    core: Arc<Core>,
    token: Arc<str>,
    downloads: Arc<str>,
}

fn env(name: &str) -> Option<String> {
    std::env::var(name).ok().filter(|v| !v.trim().is_empty())
}
fn config() -> Result<Config> {
    let listen: SocketAddr = env("TC_API_LISTEN")
        .context("TC_API_LISTEN é obrigatória (ex.: 10.0.0.5:7878).")?
        .parse()
        .context("TC_API_LISTEN inválida; use ip:porta.")?;
    ensure!(
        !listen.ip().is_unspecified(),
        "TC_API_LISTEN não pode ser 0.0.0.0 nem [::]; use o IP do container."
    );
    let token = match (env("TC_API_TOKEN"), env("TC_API_TOKEN_FILE")) {
        (Some(_), Some(_)) => bail!("Defina só uma: TC_API_TOKEN ou TC_API_TOKEN_FILE."),
        (Some(t), None) => t,
        (None, Some(f)) => std::fs::read_to_string(&f)
            .with_context(|| format!("Não foi possível ler TC_API_TOKEN_FILE ({f})."))?,
        (None, None) => bail!("Defina TC_API_TOKEN ou TC_API_TOKEN_FILE."),
    };
    let token = token.trim().to_owned();
    ensure!(
        token.len() >= 32,
        "O token precisa ter pelo menos 32 caracteres."
    );
    let downloads =
        PathBuf::from(env("TC_DOWNLOAD_DIR").context("TC_DOWNLOAD_DIR é obrigatória.")?);
    ensure!(
        downloads.is_absolute() && downloads.is_dir(),
        "TC_DOWNLOAD_DIR deve ser uma pasta absoluta existente."
    );
    let state_dir = PathBuf::from(env("TC_STATE_DIR").context("TC_STATE_DIR é obrigatória.")?);
    ensure!(state_dir.is_absolute(), "TC_STATE_DIR deve ser absoluta.");
    Ok(Config {
        listen,
        token,
        downloads,
        state_dir,
    })
}

struct ApiError(StatusCode, String);
impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        (
            self.0,
            [(header::CONTENT_TYPE, "application/json")],
            json!({"error": self.1}).to_string(),
        )
            .into_response()
    }
}
fn bad(e: impl std::fmt::Display) -> ApiError {
    let text = format!("{e:#}");
    let code = if text.contains("não encontrado") {
        StatusCode::NOT_FOUND
    } else {
        StatusCode::BAD_REQUEST
    };
    ApiError(code, text)
}
type Reply = Result<Response, ApiError>;
fn ok(value: Value) -> Reply {
    Ok((
        StatusCode::OK,
        [(header::CONTENT_TYPE, "application/json")],
        value.to_string(),
    )
        .into_response())
}
fn body(bytes: &Bytes) -> Result<Value, ApiError> {
    if bytes.is_empty() {
        return Ok(json!({}));
    }
    serde_json::from_slice(bytes)
        .map_err(|e| ApiError(StatusCode::BAD_REQUEST, format!("JSON inválido: {e}")))
}

fn same(a: &[u8], b: &[u8]) -> bool {
    let mut diff = a.len() ^ b.len();
    for i in 0..a.len().max(b.len()) {
        diff |= (a.get(i).copied().unwrap_or(0) ^ b.get(i).copied().unwrap_or(0)) as usize;
    }
    diff == 0
}
async fn auth(State(app): State<App>, request: Request, next: Next) -> Response {
    let given = request
        .headers()
        .get(header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.strip_prefix("Bearer "))
        .unwrap_or("");
    if !same(given.as_bytes(), app.token.as_bytes()) {
        return (
            StatusCode::UNAUTHORIZED,
            [
                (header::WWW_AUTHENTICATE, "Bearer"),
                (header::CONTENT_TYPE, "application/json"),
            ],
            json!({"error": "Token ausente ou inválido."}).to_string(),
        )
            .into_response();
    }
    next.run(request).await
}

async fn health() -> Reply {
    ok(json!({"ok": true, "version": env!("CARGO_PKG_VERSION"), "mode": "server"}))
}
async fn list(State(app): State<App>) -> Reply {
    ok(app.core.snapshot().await.map_err(bad)?)
}
async fn inspect(State(app): State<App>, headers: HeaderMap, bytes: Bytes) -> Reply {
    let kind = headers
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    let result = if kind.starts_with("application/x-bittorrent") {
        let add = source_bytes(bytes.to_vec()).map_err(bad)?;
        app.core.inspect_source(add).await
    } else if kind.starts_with("application/json") {
        let value = body(&bytes)?;
        let magnet = value["source"].as_str().unwrap_or("");
        if !magnet.starts_with("magnet:?") {
            return Err(ApiError(StatusCode::BAD_REQUEST, "Envie {\"source\":\"magnet:?...\"} ou o .torrent com Content-Type application/x-bittorrent.".into()));
        }
        app.core.inspect(magnet).await
    } else {
        return Err(ApiError(
            StatusCode::UNSUPPORTED_MEDIA_TYPE,
            "Use application/json (magnet) ou application/x-bittorrent (.torrent).".into(),
        ));
    };
    ok(result.map_err(bad)?)
}
async fn add(State(app): State<App>, bytes: Bytes) -> Reply {
    let mut request = body(&bytes)?;
    request["op"] = json!("add");
    // The destination is fixed by the server; clients cannot choose it.
    request["destination"] = json!(&*app.downloads);
    app.core.command(request).await.map_err(bad)?;
    ok(json!({}))
}
async fn act(app: &App, op: &str, hash: String, mut extra: Value) -> Reply {
    extra["op"] = json!(op);
    extra["hash"] = json!(hash);
    app.core.command(extra).await.map_err(bad)?;
    ok(json!({}))
}
async fn pause(State(app): State<App>, Path(hash): Path<String>) -> Reply {
    act(&app, "pause", hash, json!({})).await
}
async fn resume(State(app): State<App>, Path(hash): Path<String>) -> Reply {
    act(&app, "resume", hash, json!({})).await
}
async fn movement(State(app): State<App>, Path(hash): Path<String>, bytes: Bytes) -> Reply {
    let value = body(&bytes)?;
    act(&app, "move", hash, json!({"delta": value["delta"]})).await
}
async fn files(State(app): State<App>, Path(hash): Path<String>, bytes: Bytes) -> Reply {
    let value = body(&bytes)?;
    act(&app, "files", hash, json!({"files": value["files"]})).await
}
async fn remove(State(app): State<App>, Path(hash): Path<String>) -> Reply {
    act(&app, "remove", hash, json!({})).await
}
async fn settings_get(State(app): State<App>) -> Reply {
    let snapshot = app.core.snapshot().await.map_err(bad)?;
    ok(snapshot["settings"].clone())
}
async fn settings_put(State(app): State<App>, bytes: Bytes) -> Reply {
    let value = body(&bytes)?;
    let current = app.core.snapshot().await.map_err(bad)?;
    let current: Settings = serde_json::from_value(current["settings"].clone()).map_err(bad)?;
    let merged = json!({
        "destination": &*app.downloads,
        "max_active": value.get("max_active").cloned().unwrap_or(json!(current.max_active)),
        "download_kib": value.get("download_kib").cloned().unwrap_or(json!(current.download_kib)),
        "upload_kib": 0,
    });
    app.core
        .command(json!({"op": "settings", "settings": merged}))
        .await
        .map_err(bad)?;
    ok(json!({}))
}

fn router(app: App) -> Router {
    Router::new()
        .route("/v1/health", get(health))
        .route("/v1/torrents", get(list).post(add))
        .route("/v1/inspect", post(inspect))
        .route("/v1/torrents/{hash}", axum::routing::delete(remove))
        .route("/v1/torrents/{hash}/pause", post(pause))
        .route("/v1/torrents/{hash}/resume", post(resume))
        .route("/v1/torrents/{hash}/move", post(movement))
        .route("/v1/torrents/{hash}/files", axum::routing::put(files))
        .route("/v1/settings", get(settings_get).put(settings_put))
        .layer(DefaultBodyLimit::max(MAX_BODY))
        .layer(middleware::from_fn_with_state(app.clone(), auth))
        .with_state(app)
}

async fn run() -> Result<()> {
    let config = config()?;
    if let Some(filter) = env("TC_LOG") {
        let _ = tracing_subscriber::fmt()
            .with_env_filter(filter)
            .with_writer(std::io::stderr)
            .try_init();
    }
    std::fs::create_dir_all(&config.state_dir).context("Não foi possível criar TC_STATE_DIR.")?;
    let downloads = config.downloads.to_string_lossy().into_owned();
    let core = Core::open(config.state_dir.clone(), downloads.clone(), false, true).await?;
    // Server mode owns the destination: reset any stale value in a previous session file.
    let snapshot = core.snapshot().await?;
    let stale: Settings = serde_json::from_value(snapshot["settings"].clone())?;
    if stale.destination != downloads || stale.upload_kib != 0 {
        let fixed = json!({"destination": downloads, "max_active": stale.max_active, "download_kib": stale.download_kib, "upload_kib": 0});
        core.command(json!({"op": "settings", "settings": fixed}))
            .await?;
    }
    let app = App {
        core: core.clone(),
        token: config.token.as_str().into(),
        downloads: downloads.as_str().into(),
    };
    let listener = tokio::net::TcpListener::bind(config.listen)
        .await
        .with_context(|| format!("Não foi possível escutar em {}.", config.listen))?;
    eprintln!(
        "torrentcapitald {} escutando em {} (só baixa, sem upload)",
        env!("CARGO_PKG_VERSION"),
        config.listen
    );
    axum::serve(listener, router(app))
        .with_graceful_shutdown(async {
            let mut term =
                tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())
                    .expect("SIGTERM");
            tokio::select! {
                _ = tokio::signal::ctrl_c() => {}
                _ = term.recv() => {}
            }
        })
        .await?;
    core.command(json!({"op": "stop"})).await?;
    Ok(())
}

pub fn main() -> std::process::ExitCode {
    let runtime = match tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
    {
        Ok(r) => r,
        Err(e) => {
            eprintln!("erro: {e}");
            return std::process::ExitCode::FAILURE;
        }
    };
    match runtime.block_on(run()) {
        Ok(()) => std::process::ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("erro: {e:#}");
            std::process::ExitCode::FAILURE
        }
    }
}
