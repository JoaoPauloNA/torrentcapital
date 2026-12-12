# torrentcapitald: entrega para o servidor

Motor sem tela do TorrentCapital. **Só baixa**: não escuta conexões de entrada, não envia dados (upload desligado no motor) e, ao concluir, o torrent sai da sessão (os arquivos ficam em `TC_DOWNLOAD_DIR`; nada é apagado).

Binário: Linux x86_64, glibc ≥ 2.35 (Debian 12, Ubuntu 22.04 ou mais novo). Vem da release `daemon-vX.Y.Z` no GitHub (compilado no CI).

## Variáveis

| Variável | Obrigatória | Descrição |
| --- | --- | --- |
| `TC_API_LISTEN` | sim | `ip:porta` do container, ex. `10.0.0.5:7878`. `0.0.0.0` e `[::]` são recusados. |
| `TC_API_TOKEN_FILE` | uma das duas | Arquivo com o token (≥ 32 caracteres, modo 0600). Preferida. |
| `TC_API_TOKEN` | uma das duas | Token direto na variável. Nunca as duas ao mesmo tempo. |
| `TC_DOWNLOAD_DIR` | sim | `/mnt/hd2tb/downloads` (pasta existente; o cliente não escolhe destino). |
| `TC_STATE_DIR` | sim | Sessão e metadados, ex. `/var/lib/torrentcapital`. |
| `TC_LOG` | não | Filtro de log, ex. `info`. |

Gerar token: `openssl rand -hex 32 > /etc/torrentcapital/token && chmod 600 /etc/torrentcapital/token`.

## Porta

`7878/tcp` (sugestão), só no IP do container. O BitTorrent não abre porta nenhuma (sem entrada). A API usa HTTP simples: acesse por VPN/WireGuard/Tailscale ou ponha TLS na frente.

## systemd

1. `install -m 0755 torrentcapitald /usr/local/bin/`
2. `useradd --system torrentcapital`; `install -d -o torrentcapital /var/lib/torrentcapital`; a pasta de downloads precisa ser gravável por esse usuário.
3. `install -D -m 0600 torrentcapitald.env.example /etc/torrentcapital/env` e edite.
4. `install -m 0644 torrentcapitald.service /etc/systemd/system/` e ajuste `After=`/`Requires=` para a unidade da VPN.
5. `systemctl daemon-reload && systemctl enable --now torrentcapitald`

Também há `Dockerfile` (imagem mínima, usuário não-root) para o container.

## API (`Authorization: Bearer <token>`)

| Método e rota | Função |
| --- | --- |
| `GET /v1/health` | versão e modo |
| `GET /v1/torrents` | lista com progresso, velocidades, peers, arquivos e `settings` |
| `POST /v1/inspect` | `{"source":"magnet:?..."}` (JSON) ou corpo `.torrent` com `Content-Type: application/x-bittorrent`; devolve hash e arquivos |
| `POST /v1/torrents` | `{"hash","files":[ids],"paused":false}` adiciona o que foi inspecionado |
| `POST /v1/torrents/{hash}/pause` e `/resume` | pausar e retomar |
| `POST /v1/torrents/{hash}/move` | `{"delta":-1\|1}` prioridade |
| `PUT /v1/torrents/{hash}/files` | `{"files":[ids]}` |
| `DELETE /v1/torrents/{hash}` | tira da lista; arquivos ficam |
| `GET/PUT /v1/settings` | `max_active`, `download_kib` (upload é sempre 0) |

Estados: `checking`, `queued`, `downloading`, `paused`, `completed`, `error`. Erros: `{"error":"..."}` com 400/404/401/415.
