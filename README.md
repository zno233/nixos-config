# zno-config

Personal NixOS / nix-darwin + home-manager configuration, built with [flake-parts](https://flake.parts/) and the dendritic pattern ([import-tree](https://github.com/vic/import-tree) + [flake-file](https://github.com/vic/flake-file)).

## Overview

### Noctalia-shell
<details>
<summary>Noctalia-shell (EXPAND)</summary>

<img width="1260" alt="Screenshot from 2026-10-01 10-41-51" src="https://github.com/user-attachments/assets/54cad050-82c8-40a9-9187-45001e5a00b8" />

<img width="1260" alt="Screenshot from 2026-10-01 10-44-46" src="https://github.com/user-attachments/assets/a1736691-3f81-4662-9235-6f3ec0311a9f" />

<img width="1260" alt="Screenshot from 2026-10-01 10-43-25" src="https://github.com/user-attachments/assets/20d305e8-a00a-4f38-8f60-903f4c0556d1" />

</details>

### Waybar (archived)
<details>
<summary>Waybar (archived, EXPAND)</summary>

<img width="1260" alt="Screenshot from 2025-12-19 21-16-32" src="https://github.com/user-attachments/assets/37ce7c1f-c7bb-4a6f-b8b9-e5738f9f06e7" />

</details>

---

## System Components & Applications

| Category | Software |
| --- | :--- |
| **Kernel** | [nix-cachyos-kernel][nix-cachyos-kernel] |
| **Window Manager** | [niri][niri] |
| **Login Manager / Greeter** | [noctalia-greeter][noctalia-shell] |
| **Shell** | [zsh][zsh] + [starship][starship] |
| **Terminal** | [kitty][kitty] + [ghostty][ghostty] |
| **Bar / Shell** | [noctalia-shell][noctalia-shell] |
| **Input Method** | [fcitx5][fcitx5] + [rime_wanxiang][rime_wanxiang] |
| **Text Editor** | [winc][winc] + [helix][helix] + [lazyvim-nix][lazyvim-nix] |
| **IDE / Code** | [vscode-fhs][VSCode]  |
| **AI Coding Agents** | [claude-code][claude-code] + [opencode][opencode] , all wrapped by [agent-sandbox][agent-sandbox] |
| **System Monitor** | [btop][btop] + [mission-center][mission-center] |
| **File Manager** | [luciole][luciole] + [nemo][nemo]   |
| **Image / Photo** | [photocraft][photocraft] + [imv][imv] |
| **Fonts** | [Asuka Fonts][Asuka Fonts] + [LXGW WenKai][LXGW WenKai] |
| **Gtk & Qt Theme** | Noctalia-generated templates |
| **Cursor** | [Bibata-Modern-Ice][Bibata-Modern-Ice] |
| **Icons** | [Papirus-Dark][Papirus-Dark] |
| **Browser** | [brave][brave] + [zen-browser][zen-browser] |
| **Media Player** | [mpv][mpv] + [vlc][vlc] |
| **Music Player** | [rox][rox] + [fooyin][fooyin] + [splayer-next][splayer-next] |
| **E-book** | [Calibre][calibre] + [Readest][readest] + [Venera-next][venera-next] |
| **Note Taking** | [obsidian][obsidian]  |
### Nix Infrastructure

- **Determinate Nix** on both NixOS and Darwin; its module owns `nix.package`, so the config never sets one directly.
- **agenix** secrets, with the home-manager module enabled for user-level secrets.
- **nixpak** bubblewrap sandboxes for QQ and WeChat; **agent-sandbox** wraps AI agents with explicit `rwDirs` / `roFiles` and env allow-lists.
- **Noctalia** drives the color scheme at runtime: GTK/Qt, fzf, yazi and Zen Browser are generated from its templates instead of build-time Stylix colors; the greeter follows its synced dark scheme.

---

## Hosts

| Host | Arch | Type | Tag |
| --- | --- | --- | --- |
| `linux-laptop` | x86_64-linux | NixOS | `[N]` |

Only `linux-laptop` is actively maintained. Placeholder hosts and users are moved under `archive/` with `_`-prefixed names (`_linux-desktop`, `_homeserver`, `_macbook`, `_alice`, `_eve`). Paths containing `/_` are ignored by import-tree, so they expose no outputs.

## Nix Evaluation Flow

```mermaid
flowchart TD
    A["flake.nix"] -->|"import-tree"| B["modules/*"]
    
    B -->|"register"| C["flake.modules.nixos.*"]
    B -->|"register"| D["flake.modules.darwin.*"]
    B -->|"register"| E["flake.modules.homeManager.*"]
    
    F["hosts/*/flake-parts.nix"] -->|"mkNixos"| G["nixpkgs.lib.nixosSystem"]
    F -->|"mkDarwin"| H["nix-darwin.lib.darwinSystem"]
    
    G -->|"modules"| C
    H -->|"modules"| D
    G -->|"home-manager"| E
    H -->|"home-manager"| E
    
    K["hosts/*/configuration.nix"] -->|"imports"| L["system-types"]
    L --> L1["1 - system-minimal"]
    L1 --> L2["2 - system-default"]
    L2 --> L3["3 - system-cli"]
    L3 --> L4["4 - system-desktop"]
    
    L4 -->|"imports"| M["service-desktop + settings-desktop + programs"]
```

## Directory Tag Legend

Bracket suffixes in directory names are literal and describe the feature's usage contexts (dendritic convention):

| Tag | Meaning | Used by |
| --- | --- | --- |
| `[N]` | NixOS only | `hosts/linux-laptop`, `services/desktop`, `services/fs`, `services/printing`, `settings/base`, `settings/desktop`, `bluetooth`, `firmware`, `systemd-boot`, `nix/tools/impermanence`, `nix/tools/nixpak` |
| `[D]` | Darwin/macOS only | `nix/tools/homebrew` |
| `[ND]` | NixOS + Darwin | `nix/tools/determinate`, `nix/tools/home-manager`, `services/ssh` |
| `[nd]` | home-manager only (lowercase) | all `programs/<category>` dirs |
| `[NDn]` | NixOS + Darwin + home-manager | `users/zno`, `factory/user`, `programs/tools/cli-tools` |
| `[NDnd]` | all contexts | `nix/tools/secrets`, `settings/systemConstants`, `system-types/*` |
| `[]` | flake-parts meta wiring (no aspects) | `nix/flake-parts []` |
| *(no tag)* | grouping dir only, not a feature | `hosts/`, `users/`, `programs/`, `services/`, `system/`, `nix/`, `virt/` |

Tags describe the directory's *primary* context. Program categories are self-contained units that may expose **paired nixos/homeManager aggregators** — e.g. `game.nix` registers both `nixos.game` and `homeManager.game`; the nixos side reaches hosts via `programs.nix` → `nixos.programs` → `system-desktop`. The tag reflects the primary (home-manager) surface; individual files may additionally register one-off other-class aspects (e.g. `browsers [nd]/brave.nix` also registers `nixos.brave`).

Tags reflect *usage contexts*, not necessarily the registration class: e.g. `systemConstants [NDnd]` registers under `flake.modules.generic` but is imported into all three contexts.

`import-tree` ignores any path containing `/_`. Directories and files prefixed with `_` are intentionally inactive and are not imported. Placeholder hosts/users live under `*/archive/_...` and follow this rule.

## Architecture

### System Types
System builds compose layers via `modules/system/system-types/`:
1. **`1-system-minimal`** — base nixpkgs config, overlays (NUR, `nix-packages`, local `pkgs/`), substituters (CERN mirror, nix-community, Determinate, lantian, numtide), `allowUnfree`, stateVersion
2. **`2-system-default`** — imports system-minimal + determinate + home-manager + secrets + systemConstants (+ homebrew on darwin)
3. **`3-system-cli`** — imports system-default + system-base + ssh + cli-tools + virt (nixos); system-default + ssh + cli-tools (darwin); system-default (home-manager)
4. **`4-system-desktop`** — imports system-cli + service-desktop + settings-desktop + programs (nixos); system-cli (darwin); system-cli + programs (home-manager)

### Flake Wiring (Dendritic Pattern)
- `flake.nix` is generated by **flake-file** and uses `import-tree ./modules` to auto-discover all modules; inputs are declared next to their module via `flake-file.inputs`
- `modules/nix/flake-parts []/dendritic-tools.nix` — imports flake-parts + flake-file + import-tree; defines all systems
- `modules/nix/flake-parts []/lib.nix` — defines `flake.lib` helpers: `mkNixos`, `mkDarwin`, `mkHomeManager`
- Each host adds a `flake-parts.nix` that calls `mkNixos` or `mkDarwin`
- Modules register themselves under `flake.modules.nixos.<name>`, `flake.modules.darwin.<name>`, or `flake.modules.homeManager.<name>`

### User Registration Pattern
- `modules/users/meta.nix` — defines `flake.meta.users` option (homeDirectory, email, configDirectory per user) + `flake.meta.mainUserName` (selector) + `flake.meta.mainUser` (resolved record)
- Factory `modules/factory/user [NDn]/user.nix` — creates user with nixos + darwin + home-manager config via `config.flake.factory.user`
- All users are **host-attached**: no standalone `flake-parts.nix`; pulled in only by `hosts/<host>/users/<name>.nix`

## Commands

```bash
# Build NixOS
sudo nixos-rebuild switch --flake .#linux-laptop

# Regenerate flake.nix (after adding/removing inputs in flake-parts)
nix run .#write-flake

# Flake evaluation
nix flake show
nix flake check --no-build
nix eval .#nixosConfigurations.linux-laptop.config.system.build.toplevel.name

# Dry-run
nixos-rebuild dry-run --flake .#linux-laptop

# Update inputs
nix flake update
nix flake update nixpkgs
```

## Credits

Other dotfiles that I ~~copied~~ learned from:
- [dendritic-design-with-flake-parts](https://github.com/Doc-Steve/dendritic-design-with-flake-parts)
- [ryan4yin/nix-config](https://github.com/ryan4yin/nix-config)
- [Frost-Phoenix/nixos-config](https://github.com/Frost-Phoenix/nixos-config)

<!-- Links -->

[nix-cachyos-kernel]: https://github.com/xddxdd/nix-cachyos-kernel
[niri]: https://github.com/niri-wm/niri
[noctalia-shell]: https://github.com/noctalia-dev/noctalia-shell
[kitty]: https://sw.kovidgoyal.net/kitty/
[ghostty]: https://ghostty.org/
[starship]: https://starship.rs/
[btop]: https://github.com/aristocratos/btop
[mission-center]: https://gitlab.com/mission-center-devs/mission-center
[nemo]: https://github.com/linuxmint/nemo/
[zsh]: https://ohmyz.sh/
[fcitx5]: https://github.com/fcitx/fcitx5
[rime_wanxiang]: https://github.com/amzxyz/rime_wanxiang
[helix]: https://helix-editor.com/
[VSCode]: https://github.com/microsoft/vscode
[opencode]: https://github.com/opencode-ai/opencode
[claude-code]: https://github.com/anthropics/claude-code
[mpv]: https://github.com/mpv-player/mpv
[vlc]: https://www.videolan.org/vlc/
[fooyin]: https://github.com/fooyin/fooyin
[rox]: https://github.com/zealsprince/rox
[splayer-next]: https://github.com/SPlayer-Dev/SPlayer-Next
[obsidian]: https://obsidian.md/
[OBS]: https://obsproject.com/
[zen-browser]: https://zen-browser.app/
[Maple Mono]: https://github.com/subframe7536/maple-font
[Asuka Fonts]: https://github.com/zno233/asuka-fonts
[LXGW WenKai]: https://github.com/lxgw/LxgwWenKai
[Papirus-Dark]: https://github.com/PapirusDevelopmentTeam/papirus-icon-theme
[Bibata-Modern-Ice]: https://www.gnome-look.org/p/1197198
[brave]: https://github.com/brave/brave-browser
[lazyvim-nix]: https://github.com/pfassina/lazyvim-nix
[agent-sandbox]: https://github.com/archie-judd/agent-sandbox.nix
[nixpak]: https://github.com/nixpak/nixpak
[idea]: https://www.jetbrains.com/idea/
[calibre]: https://calibre-ebook.com/
[readest]: https://github.com/readest/readest
[venera-next]: https://github.com/CyrilPeng/Venera-Next
[wps]: https://www.wps.com/
[steam]: https://store.steampowered.com/
[podman]: https://podman.io/
[audacity]: https://www.audacityteam.org/
[winc]: https://winc.si/
[photocraft]: https://github.com/storytold/photocraft
[imv]: https://sr.ht/~exec64/imv/
[luciole]: https://github.com/noctalia-dev/luciole