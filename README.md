<p align="center">
  <img src="assets/banner.svg" alt="TorrentCapital — seus downloads, sob seu controle" width="100%">
</p>

<p align="center">
  <a href="https://github.com/JoaoPauloNA/torrentcapital/releases/latest"><img alt="Baixar para macOS" src="https://img.shields.io/badge/baixar-macOS-087d72?style=for-the-badge&amp;logo=apple&amp;logoColor=white"></a>
  <a href="LICENSE"><img alt="Licença Apache 2.0" src="https://img.shields.io/badge/licença-Apache_2.0-164e63?style=for-the-badge"></a>
  <a href="https://github.com/JoaoPauloNA/torrentcapital/actions"><img alt="Verificações" src="https://github.com/JoaoPauloNA/torrentcapital/actions/workflows/ci.yml/badge.svg"></a>
</p>

**TorrentCapital** é um cliente de torrents exclusivo para macOS, com interface em SwiftUI e motor em Rust. Abra um magnet link ou um `.torrent`, escolha os arquivos e acompanhe a transferência em uma biblioteca organizada. Sem conta, anúncios ou interface web embutida.

> **Primeira versão para testes.** O instalador atual é para Apple Silicon e macOS 14 ou posterior. A assinatura do aplicativo é ad hoc; ainda não há assinatura Developer ID nem notarização Apple. As atualizações têm assinatura Ed25519 própria e são verificadas pelo Sparkle.

## Instalar

1. Baixe o **TorrentCapital.dmg** na [release mais recente](https://github.com/JoaoPauloNA/torrentcapital/releases/latest).
2. Abra o instalador e arraste **TorrentCapital** para **Aplicativos**.
3. Ejete o disco e abra o app em Aplicativos.

O instalador usa a disposição clássica: aplicativo à esquerda, pasta Aplicativos à direita. Se o macOS bloquear a abertura por falta de notarização, confira a origem do download e use a opção **Abrir Mesmo Assim** em Ajustes do Sistema → Privacidade e Segurança. Não é necessário desativar o Gatekeeper.

## O que já funciona

| Recurso | Comportamento |
| --- | --- |
| Magnet e `.torrent` | Visualização dos metadados antes de iniciar a transferência. |
| Seleção de arquivos | Escolha antes de baixar e altere a seleção depois. |
| Fila | Prioridade ajustável e de 1 a 20 downloads simultâneos. |
| Pausa e retomada | Controles individuais e comandos para toda a biblioteca. |
| Limites globais | Download e upload em KiB/s; zero significa ilimitado. |
| Sessão persistente | Torrents, seleção, prioridade, pausas e preferências sobrevivem ao reinício. |
| Acompanhamento | Progresso, velocidades, peers, tempo restante e proporção de envio. |
| Integração macOS | Finder, busca, arrastar `.torrent`, atalhos e abertura de magnet links. |
| Atualizações | Busca automática, download em segundo plano e verificação de assinatura. |
| Remoção segura | Remover um torrent da biblioteca mantém os arquivos no disco. |

No app local, torrents concluídos continuam compartilhando até serem pausados. No **modo servidor** (`torrentcapitald`, veja [deploy/README.md](deploy/README.md)) o motor só baixa: não envia dados nem aceita conexões de entrada, e o torrent sai da sessão ao concluir (os arquivos ficam no disco). Eles não ocupam as vagas de download da fila. Torrents com vários arquivos recebem uma subpasta no destino escolhido. O motor pode criar arquivos vazios ou reservar espaço para itens não selecionados, sem baixar seu conteúdo; peças compartilhadas entre arquivos também podem exigir bytes adjacentes.

## Uso rápido

- **⌘N** abre a entrada de magnet link.
- **⌘O** abre um arquivo `.torrent`.
- Selecione um torrent para ver detalhes e editar seus arquivos.
- Use o menu de contexto para subir ou descer na fila e abrir o destino no Finder.
- Em **TorrentCapital → Preferências**, ajuste pasta, concorrência e limites.
- Em **TorrentCapital → Buscar atualizações**, verifique uma nova versão imediatamente.

## Atualizações para testar sem reinstalar

O [Sparkle](https://sparkle-project.org/) consulta o canal público das releases a cada hora. A busca e o download automáticos podem ser desligados nas preferências. O framework apresenta os controles de instalação; o encerramento do app salva e interrompe a sessão antes da troca de versão.

Cada release publica o instalador, o arquivo de atualização e o `appcast.xml`. O app contém apenas a chave pública. A chave privada permanece no Keychain do mantenedor e no secret de release do GitHub; ela nunca faz parte deste repositório. Pacotes sem assinatura válida são recusados.

Veja [como publicar uma versão](docs/releases.md). O canal é de testes enquanto o projeto estiver em `0.x`.

## Compilar no seu Mac

Requisitos: Xcode com Swift 6, Rust estável com suporte à edição 2024, Python 3 e acesso à internet para resolver as dependências na primeira compilação. O `Cargo.lock` e o `Package.resolved` fixam as versões utilizadas.

```sh
git clone https://github.com/JoaoPauloNA/torrentcapital.git
cd torrentcapital
bash scripts/build.sh
bash scripts/dmg.sh
```

O resultado fica em `~/Library/Caches/TorrentCapitalBuild/dist/`. Os temporários também ficam no cache local, permitindo manter o código em um volume externo ou compartilhamento SMB sem executar ferramentas nele.

Para escolher a saída:

```sh
bash scripts/build.sh "$PWD/dist"
bash scripts/dmg.sh "$PWD/dist"
```

Abra `Package.swift` no Xcode para editar a interface. Compile primeiro a biblioteca Rust com `scripts/build.sh`. O script empacota a biblioteca e o Sparkle dentro do `.app`; não é necessário instalar um servidor ou serviço separado. A compilação local usa a arquitetura do Mac. A distribuição inicial e a CI usam Apple Silicon; Intel ainda não foi validado.

## Arquitetura

```mermaid
flowchart LR
    UI[SwiftUI · biblioteca e preferências] --> Bridge[ABI C · mensagens JSON]
    Bridge --> Rust[Rust · sessão e fila]
    Rust --> Engine[librqbit · protocolo BitTorrent]
    Rust --> Disk[Sessão e arquivos no disco]
    UI --> Updates[Sparkle · releases assinadas]
```

| Caminho | Responsabilidade |
| --- | --- |
| `Sources/TorrentCapital/` | Interface, estado da biblioteca e integração com macOS. |
| `engine/` | Motor Rust, fila, persistência e operações de torrent. |
| `Bridge/` | Contrato C entre Swift e Rust, sem servidor HTTP. |
| `scripts/` | Compilação, instalador, testes e publicação. |
| `Tests/integration.py` | Tracker e peer locais para transferências reproduzíveis. |
| `.github/workflows/` | Verificação do código e publicação de releases. |

As chamadas do motor ficam fora da thread da interface. O runtime usa dois workers e limita cada torrent a 40 peers. A biblioteca é atualizada uma vez por segundo. Isso mantém a implementação contida; consumo de memória e energia em uso prolongado ainda precisa de medição.

## Testes

```sh
bash scripts/test.sh
```

A suíte verifica entradas inválidas, contrato C, resolução de magnet, seleção de arquivos, transferência real contra um peer local, integridade SHA-1, limite de concorrência, reordenação, pausa/retomada, remoção sem apagar arquivos e restauração em um novo processo. Os dados de teste são gerados localmente; nenhum conteúdo de terceiros é necessário.

## Dados e limites atuais

- A sessão fica em `~/Library/Application Support/TorrentCapital/`. Os downloads ficam na pasta escolhida pelo usuário.
- O estado é salvo com substituição atômica. Ao reabrir, o motor verifica as peças no disco antes de retomar; bibliotecas grandes podem levar algum tempo nessa etapa.
- Se um volume estiver desmontado, o torrent apresenta erro e pode ser retomado quando o destino voltar.
- Metadados de magnets têm prazo de 90 segundos. Sem peers disponíveis, use um `.torrent` ou tente novamente depois.
- BitTorrent não oculta seu endereço IP de peers e trackers. Não há VPN integrada, proxy configurável ou vínculo de interface nesta versão.
- A interface está em português. A distribuição pública ainda não passou por notarização, teste em Intel ou teste prolongado de carga.

## Contribuir

Abra uma [issue](https://github.com/JoaoPauloNA/torrentcapital/issues) com a versão do app, versão do macOS, passos para reproduzir e resultado esperado. Não publique magnet links privados, passkeys de trackers ou arquivos pessoais nos relatos.

Para mudanças no motor, execute a suíte antes de abrir o pull request. Para mudanças visuais, descreva o comportamento e inclua uma captura da interface quando ela ajudar.

## Licença e créditos

[Apache License 2.0](LICENSE). As dependências preservam suas próprias licenças; consulte [os créditos completos](THIRD_PARTY.md).

O motor usa [librqbit](https://github.com/ikatson/rqbit), e as atualizações usam [Sparkle](https://github.com/sparkle-project/Sparkle). O fluxo de instalação foi inspirado no layout de arrastar e soltar do projeto WallPeer_local.
