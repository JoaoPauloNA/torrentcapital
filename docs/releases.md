# Publicar uma versão

A distribuição usa GitHub Releases e Sparkle 2.10.1. O app consulta `https://github.com/JoaoPauloNA/torrentcapital/releases/latest/download/appcast.xml`. O feed e o arquivo de atualização têm assinatura Ed25519. A chave pública está no `Info.plist`; a privada não entra no Git.

## Publicação automática

1. Atualize `CFBundleShortVersionString` e `CFBundleVersion` no `Info.plist`, a versão em `engine/Cargo.toml` e o lockfile. O número de build segue `major × 1.000.000 + minor × 1.000 + patch`; `0.1.0` corresponde a `1000`. Minor e patch devem ser menores que 1000.
2. Atualize `docs/release-notes.md` com as mudanças destinadas a quem usa o app.
3. Execute `bash scripts/test.sh` e confira a interface e o instalador.
4. Faça commit e envie a tag correspondente:

```sh
git tag -a v0.1.1 -m 'TorrentCapital 0.1.1'
git push origin main v0.1.1
```

O workflow compila para Apple Silicon, executa os testes, cria o DMG, assina o ZIP e o appcast e publica tudo como release mais recente. O secret `SPARKLE_PRIVATE_KEY` está configurado somente para o repositório. Pull requests não recebem a chave nem publicam atualizações. O canal usa releases normais, pois a URL `/latest` do GitHub não seleciona pré-releases; a condição experimental fica explícita nas notas de versões `0.x`.

O app verifica a cada hora. **Buscar atualizações…** permite testar imediatamente. Instale a versão anterior em Aplicativos, publique uma versão com build maior e valide a troca e a retomada da sessão. Não sobrescreva arquivos de uma release já publicada: publique uma nova versão para manter assinaturas e rastreabilidade.

## Compilação e assinatura locais

```sh
bash scripts/build.sh "$PWD/dist"
bash scripts/dmg.sh "$PWD/dist"
bash scripts/release.sh "$PWD/dist" 0.1.0
```

A assinatura local procura o item Sparkle da conta `app.torrentcapital.updates` no Keychain. Em um ambiente de CI, o script usa `SPARKLE_PRIVATE_KEY` via entrada padrão do utilitário, sem incluir a chave na linha de comando. Nunca grave a chave no repositório, no instalador ou em logs.

A assinatura Ed25519 autentica as atualizações; ela não substitui Developer ID nem notarização Apple. Esta primeira distribuição usa assinatura ad hoc do aplicativo. Para distribuição ampla, será necessário configurar a identidade de assinatura Apple, hardened runtime e notarização antes de anunciar suporte fora dos testes.

## Verificar a assinatura

`Tests/verify-update.swift` verifica um arquivo com a chave pública do `Info.plist` e a assinatura `sparkle:edSignature` do appcast, e confirma que a alteração de um byte invalida o pacote:

```sh
swift Tests/verify-update.swift CHAVE_PÚBLICA ASSINATURA CAMINHO_DO_ZIP
```

## Artefatos

| Arquivo | Uso |
| --- | --- |
| `TorrentCapital.dmg` | Instalação por arrastar e soltar. |
| `TorrentCapital-VERSÃO-arm64.zip` | Pacote consumido pelo Sparkle. |
| `appcast.xml` | Feed assinado com versão, compatibilidade, URL e assinatura. |
| `SHA256SUMS` | Conferência manual dos arquivos publicados. |

O cache de ferramentas fica em `~/Library/Caches/TorrentCapitalBuild/`. O build nunca depende de executar binários no compartilhamento onde o código foi salvo.
