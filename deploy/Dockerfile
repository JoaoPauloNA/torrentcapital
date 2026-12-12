# Imagem de execução. O binário vem pronto da release (compilado no GitHub CI).
# Uso: docker build -t torrentcapitald .   (com o binário torrentcapitald nesta pasta)
FROM debian:bookworm-slim
RUN useradd --system --uid 10001 --no-create-home torrentcapital \
 && mkdir -p /var/lib/torrentcapital /downloads \
 && chown torrentcapital /var/lib/torrentcapital
COPY --chmod=0755 torrentcapitald /usr/local/bin/torrentcapitald
USER torrentcapital
ENV TC_DOWNLOAD_DIR=/downloads TC_STATE_DIR=/var/lib/torrentcapital
# Defina TC_API_LISTEN (IP do container:porta) e TC_API_TOKEN_FILE (secret montado) ao rodar.
VOLUME ["/var/lib/torrentcapital", "/downloads"]
EXPOSE 7878
ENTRYPOINT ["/usr/local/bin/torrentcapitald"]
