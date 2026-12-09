# nixos-config

Configuração declarativa das máquinas de Wagner, construída a partir
das ideias do [`ramosrafh/nixconfig`](https://github.com/ramosrafh/nixconfig),
sem carregar os usuários, pacotes locais ou ajustes de hardware daquele
repositório.

## Máquinas

O notebook principal é o ASUS Zenbook 14 OLED UX3402ZA (`zenbook`):

- Intel Core i7-1260P, 16 GiB de RAM e Intel Iris Xe;
- tela OLED 2880x1800, usada com escala 1,75;
- NVMe Intel SSD 670p de 1 TB em `/dev/nvme0n1`.

O Dell Precision 5530 (`precision`) é o notebook anterior:

- Intel Core i7-8850H, 32 GiB de RAM;
- Intel UHD 630 como GPU principal;
- NVIDIA Quadro P2000 sob demanda com `nvidia-offload`;
- NVMe SK hynix PC401 de 1 TB em `/dev/nvme0n1`.

Todos usam NixOS 26.05, Niri e Home Manager.

O desktop novo (`desktop-novo`) usa Ryzen 7 5700X, 64 GiB de RAM e AMD Radeon
Navi 32. O WDC de 1 TB contém o NixOS instalado com LUKS2/Btrfs; o Kingston de
500 GB fica reservado para Windows. A configuração reutiliza o desktop e o
perfil de agentes do `ryzen`, sem importar seu hardware ou seu layout de disco.
Veja `docs/migracao-desktop-novo.md` antes de ativar ou remover o módulo temporário.

## Como ler esta configuração

`flake.nix` fixa as dependências e monta as configurações `zenbook`, `precision`,
`ryzen` e `desktop-novo`.
Os módulos em `hosts/` contêm o que depende de cada máquina. `modules/nixos`
descreve o sistema compartilhável e `modules/home` descreve a sessão gráfica e
as preferências do usuário `wagner`.

O visual usa a paleta Nord no terminal, no DankMaterialShell e nos clientes de
desenvolvimento, com Niri e o wallpaper padrão em
`assets/wallpapers/1330829.jpeg`. `Mod+W` abre o seletor dos sete wallpapers
disponíveis e mantém a escolha entre reinícios.

Ryzen e Zenbook usam Kitty como terminal padrão, com Hack Nerd Font e paleta
Nord. `Mod+Enter` abre Kitty; `TERMINAL` e `xdg-terminal-exec` também o
selecionam. Kitty oferece o protocolo de imagens necessário para mascotes do
Codex. Ao usar Herdr remote, a detecção desse suporte no Codex remoto também
depende das informações de terminal repassadas pelo Herdr.

## Ferramentas de desenvolvimento

O Home Manager instala Zed (`zed`) e Query On (`query-on`)
nas máquinas de uso diário. Query On é um cliente nativo para PostgreSQL e
ClickHouse. Também são instalados Codex, Claude Code, `btop`, Node.js, pnpm e
utilitários básicos de desenvolvimento. `codex` já abre usando o proxy da
Driva; `codex-openai`
preserva o cliente sem esse override.
O Zenbook também instala o cliente desktop Grok Bot para Linux x64.
O Driva Meetings (`mind-meet-desktop`) também é instalado no Zenbook, com o
nome **Driva Meetings** no menu de aplicativos. O pacote é compilado do código
fixado no input `meetings-desk`, com os hashes das dependências em
`packages/meetings-desk.nix`. O repositório é privado: em uma máquina nova,
autentique o Git com `gh auth login` e `gh auth setup-git` antes do rebuild.
O áudio usa o PipeWire/PulseAudio e a sessão é salva no GNOME Keyring, já
habilitados pelo sistema. O log fica em
`~/.local/share/io.driva.meetings.desktop/logs/app.log`.

O Home Manager também persiste `model_provider = "driva_proxy"` no arquivo de
configuração do Codex, preservando as demais preferências. O app recarrega esse
arquivo ao criar conversas; apenas definir o provedor no wrapper não basta.
`codex-openai` seleciona explicitamente o provedor oficial.
Conversas existentes preservam o provedor de criação. Ao mudar o provedor,
inicie uma conversa nova ou crie uma cópia do histórico com o provedor desejado.
O wrapper respeita o modelo e o nível de raciocínio salvos no Codex. A chave é
lida antes de iniciar o cliente e fornecida por `env_key`, evitando executar
um comando de autenticação durante a atualização do catálogo de modelos.
`codex update` (ou `codex-openai update`) baixa a última release estável para
`~/.local/share/codex-cli` e a ativa sem `sudo` ou rebuild. O Nix mantém a
versão empacotada como reserva, usada antes da primeira atualização local.
Depois de alterar este wrapper, aplique a configuração do host uma vez com
`sudo nixos-rebuild switch --flake ~/nixos-config#ryzen`.
Para Claude Code, há também os aliases `claude-max`, `claude-codex` e
`claude-glm`. O tema Nord do Codex é persistido pelo Home Manager; o Claude
Code usa o tema padrão (troque em `/config`, se quiser).
O pacote Nix do Claude Code está fixado em **2.1.340**, independentemente da
versão do canal NixOS. Para atualizar, consulte
`https://downloads.claude.ai/claude-code-releases/latest` e ajuste a versão e
os checksums do `manifest.json` oficial em `packages/claude-code.nix`.
Depois aplique a configuração do host: o pacote no Nix Store não se autoatualiza.
No `servidor-principal`, que é o próprio ai-server, Claude Code (`claude`) usa
o proxy Driva com as configurações padrão, sem tema nem aliases de modelos. A
ativação do Home Manager grava `ANTHROPIC_BASE_URL` e a chave de
`~/.config/driva/proxy-key` no `env` de `~/.claude/settings.json`, então ele
funciona também fora do Fish. O Fish limpa overrides antigos do proxy herdados
pela sessão. OpenCode e Codex também usam o proxy;
o uso de proxy nos outros hosts é preservado.

O Pi (`pi`) também abre usando o proxy da Driva e é instalado nos dois hosts.
O Home Manager escreve `~/.pi/agent/models.json` com o catálogo do proxy: os
modelos GPT, GLM e Kimi ficam no provedor `driva`, que fala Responses, e os
modelos Claude ficam em `driva-claude`, que fala Anthropic Messages. O proxy só
roteia Claude pelo prefixo `claude/`, o mesmo usado em
`ANTHROPIC_DEFAULT_*_MODEL`. Cada modelo declara a janela de contexto que o
endpoint aceita e apenas os níveis de raciocínio que ele suporta. O Pi relê esse
arquivo sempre que o seletor de modelos abre.

A credencial compartilhada por esses clientes fica somente na máquina, em
`~/.config/driva/proxy-key`, com permissão `0600`. Esse arquivo não pertence ao
repo e nunca passa pelo Nix store.

O OpenCode CLI v2 (`opencode`) também usa essa chave e o proxy Driva, com a VPN
conectada. O modelo padrão é `driva/gpt-6.1-sol`; use `/models` para selecionar
GPT, GLM ou Claude. GPT e GLM usam Responses, enquanto Claude usa
Anthropic Messages no provedor `driva-claude`. `opencode models` lista o
catálogo e `opencode run "sua pergunta"` executa um pedido pelo terminal.
O Home Manager mantém `~/.config/opencode/opencode.json` e `cli.json`, incluindo
o tema Nord. Para atualizar a versão, altere `version` e `hash` em
`packages/opencode.nix` e aplique um rebuild. A instalação usa o pacote nativo
oficial `@opencode/cli-linux-x64`, pois as releases V1 do GitHub têm outro ciclo.
O catálogo do OpenCode omite Kimi, ausente do inventário atual do proxy, e Fable,
cujo alias está anunciado mas aponta para um upstream indisponível.

## Armazenamento planejado

Esta seção se refere aos hosts com layout disko. O `desktop-novo` já está
instalado e usa seus UUIDs e subvolumes atuais; não executar disko nesse host.

Nos hosts com disko, o instalador apaga o NVMe inteiro e cria:

- GPT e uma partição EFI de 1 GiB;
- LUKS2 no restante do disco;
- Btrfs com subvolumes separados para `/`, `/home`, `/nix`, `/var/log`, cache
  e snapshots;
- zram, sem swap em disco e sem hibernação nesta primeira versão.

O script destrutivo não deve ser executado antes da revisão descrita em
[`install.md`](install.md). A política de energia que alterna entre
`performance` na tomada e `power-saver` na bateria fica em
`modules/nixos/laptop-power.nix` e é importada pelos notebooks.

## Comandos depois da instalação

O Zenbook instala o Tailscale e inicia `tailscaled` automaticamente. Depois de
aplicar a configuração, conecte a máquina à sua conta com `sudo tailscale up`
e abra o link de autenticação informado. Confira a conexão com `tailscale status`.
A autenticação fica local em `/var/lib/tailscale`, fora do repositório.

Aplicar uma alteração:

```bash
sudo nixos-rebuild switch --flake ~/nixos-config#zenbook
```

Para atualizar o Grok Bot, altere `version`, a URL e o hash em
`packages/grok-bot.nix` e aplique o sistema com o comando acima. Ativar apenas
o Home Manager do usuário não atualiza a geração usada no boot: ao reiniciar,
o serviço `home-manager-wagner` reaplica a configuração antiga e pode remover
os atalhos novos. Depois do `switch`, feche e reabra o Grok Bot para executar
o novo binário.

O Rakazo também é instalado no Zenbook como aplicativo, com ícone no menu e
comando `rakazo`. Para atualizar, altere `version` e `hash` em
[`packages/rakazo.nix`](packages/rakazo.nix) e aplique o sistema. O pacote pode
ser compilado separadamente com `nix build .#rakazo`.

Para atualizar o Pi, altere `version` e `hash` em
[`packages/pi.nix`](packages/pi.nix), usando o hash SRI do asset
`pi-linux-x64.tar.gz` da release desejada. Depois valide e aplique:

```bash
nix flake check
sudo nixos-rebuild switch --flake ~/nixos-config#zenbook
```

O `pi update` não altera essa instalação porque o executável vem do Nix Store;
o wrapper `pi` é recriado pelo Home Manager quando a geração do sistema muda.

No desktop Ryzen, use o alvo correspondente:

```bash
sudo nixos-rebuild switch --flake ~/nixos-config#ryzen
```

O perfil Ryzen mantém a mesma configuração visual, mas deixa o Niri detectar
automaticamente os monitores conectados. `minimalAgentSetup` reduz apenas as
ferramentas de agentes e não remove o tema, o terminal, o DMS ou os wallpapers.

No Ryzen, o Codex substitui o Pi. Execute `codex` e use `/model` para escolher
entre os modelos GPT, Claude, GLM e Kimi do proxy Driva. A chave continua em
`~/.config/driva/proxy-key`, fora do Git e do Nix Store; a VPN precisa estar
conectada. O Fable usa o identificador `claude/claude-fable-5-1` para selecionar
a rota correta do proxy. `codex-openai` continua disponível para acesso direto
à OpenAI, com autenticação própria. O rebuild remove o Pi e seus arquivos
declarativos apenas do Ryzen, preservando as sessões e os demais dados locais
em `~/.pi`. A instalação do Pi no Precision não muda.

O `ai-memory` registra o próprio MCP e os próprios hooks escrevendo direto em
`~/.codex`, fora do controle do Nix. Ligar `minimalAgentSetup` em um host que já
rodou o perfil completo remove o pacote e o serviço, mas deixa para trás
`~/.codex/hooks.json`, a entrada `[mcp_servers.ai-memory]` e
`~/.local/share/ai-memory`. Os hooks seguem gravando no spool sem nenhum daemon
para drená-lo, então essa limpeza precisa ser feita à mão no host.

O DMS lê `settings.json` uma única vez, na inicialização. O `switch` troca o
symlink para a nova geração, mas o processo em execução continua com os valores
antigos, então qualquer alteração em `modules/home/dank-material-shell.nix`
exige um restart explícito em qualquer host:

```bash
systemctl --user restart dms.service
```

Testar a avaliação sem trocar o sistema atual:

```bash
sudo nixos-rebuild dry-build --flake ~/nixos-config#zenbook
```

Rodar um programa com a Quadro P2000 no Precision:

```bash
nvidia-offload programa
```

## Primeiros atalhos do Niri

O `Mod` do Niri é a tecla `Alt` no Zenbook e `Super` (Windows) nos demais hosts.

- `Mod+Enter`: terminal;
- `Mod+R`: buscar aplicativo;
- `Mod+W`: escolher o wallpaper;
- `Mod+Shift+4`: capturar uma imagem da tela;
- `Mod+Shift+5`: selecionar uma área, escolher o áudio e iniciar/parar a
  gravação da tela (salva em `~/Videos/Gravações`);
- `Mod+E`: arquivos;
- `Mod+Q`: fechar janela;
- `Mod+V`: abrir o histórico e colar o item selecionado;
- `Mod+H/J/K` ou setas: navegar;
- `Mod+1` até `Mod+9`: trocar de workspace;
- `Mod+Shift+1` até `Mod+Shift+9`: mover a janela;
- `Mod+L`: bloquear a sessão;
- `Mod+Shift+/`: mostrar todos os atalhos.

O teclado mantém `Esc` e `Caps Lock` em suas funções normais.
`´` + `c` produz `ç` (e `´` + `C` produz `Ç`).

## Herdr no servidor-principal

O servidor-principal roda um servidor Herdr headless persistente
(`modules/home/herdr-server.nix`, serviço de usuário `herdr`, com linger do
wagner). Na subida ele garante o workspace `main` (cwd `~/Projects`) com um
agente `opencode`. A integração OpenCode do Herdr é instalada de forma
declarativa.

- Do PC: `herdr --remote wagner@servidor-principal`. Reaproveita o servidor
  da sessão default, sem subir um segundo servidor.
- Por SSH: `herdr agent list`, `herdr agent prompt opencode "..." --wait`,
  `herdr agent read opencode`.
- O serviço não reinicia no switch, porque isso mataria os panes. Para pegar
  uma versão nova: `systemctl --user restart herdr`.

## Herdr app

O zenbook tem o app gráfico do Herdr (`herdr-app`, `packages/herdr-app.nix`),
que fica separado da TUI: os terminais dele rodam no herdr-core (`hc`,
`packages/herdr-core.nix`), não no servidor `herdr`. O herdr-core vai para
todos os hosts, porque cada máquina que o app acessa precisa do seu. Ele
sobe como unidade do systemd do usuário e, com linger, segue rodando depois
do logout.

- Outra máquina: no app, em Settings > Machines (ou `hc machine add
  wagner@servidor-principal`). O app encontra o herdr-core do Nix por SSH.
- Os dois pacotes vêm fixados em versão e hash. As atualizações automáticas
  do app ficam desligadas (`HERDR_APP_NO_UPDATE`), e o herdr-core do Nix não
  é trocado nem pelo app nem por `hc update`. Para atualizar, troque `version`
  e `hash` nos dois arquivos (as versões estão em
  `https://releases.herdr.dev/app/latest.json` e
  `https://releases.herdr.dev/core/latest.json`) e aplique o rebuild nas
  máquinas. Depois do switch, `hc server restart` sobe o core na nova versão
  sem matar os terminais.
