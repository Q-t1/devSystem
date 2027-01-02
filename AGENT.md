# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

A Nix flake managing NixOS system configurations and Home Manager user configurations across multiple machines. All hosts share `config/common/home.nix` as a base; each host extends it with a profile-specific `home.nix`.

## Commands

Apply a profile (NixOS):
```
sudo nixos-rebuild switch --flake .#<profile>
```

Apply a standalone Home Manager profile (macOS — Nix there is Determinate Nix,
with no NixOS/nix-darwin layer):
```
home-manager switch --flake .#macos
```

Format Nix files:
```
nix fmt
```

Build a profile without activating (useful for CI / syntax checks):
```
nix build --print-out-paths '.#nixosConfigurations.<profile>.config.system.build.toplevel' \
  --no-link \
  --extra-experimental-features nix-command \
  --extra-experimental-features flakes
```

For `kind = "home"` profiles the attribute is `homeConfigurations.<profile>.activationPackage`
instead.

## Architecture

### Profile auto-discovery

`flake.nix` reads every subdirectory of `config/profiles/` and imports its `host.nix`. That file declares two fields:

```nix
{ system = "x86_64-linux"; kind = "nixos"; }
```

- `kind = "nixos"` → entry goes into `nixosConfigurations`, combining `configuration.nix` + Home Manager inline
- `kind = "home"` → entry goes into `homeConfigurations` (standalone Home Manager only); no `configuration.nix` is read

Two optional fields override flake-wide defaults (see `config/profiles/macos/host.nix`):

- `username` — defaults to `"qt1"`
- `homeDirectory` — defaults to `/Users/<username>` on a `*-darwin` system, `/home/<username>` otherwise

Adding a new host requires only a new directory with `host.nix`, `home.nix`, and — for `kind = "nixos"` — `configuration.nix`; no edits to `flake.nix`.

### Layer order (NixOS hosts)

1. `config/modules/nix-settings.nix` and `config/modules/claude-code.nix` — always applied globally (nix experimental features; the `claude-code` overlay)
2. `config/profiles/<profile>/configuration.nix` — system-level config; imports hardware, modules, etc.
3. `config/common/home.nix` — shared Home Manager base (zsh, git, neovim, zed, nil/nixd LSPs)
4. `config/profiles/<profile>/home.nix` — profile-specific Home Manager additions

### Layer order (standalone Home hosts — `macos`)

There is no system layer: Determinate Nix owns `/nix` and `/etc/nix/nix.conf`,
so `nix-settings.nix` / `claude-code.nix` (both NixOS modules) do not apply.
`mkHome` in `flake.nix` covers what they would have: it instantiates nixpkgs
with the `claude-code` overlay and `allowUnfree = true`.

1. `config/common/home.nix` — shared Home Manager base
2. `config/profiles/macos/home.nix` — profile-specific additions

Anything the shared base pulls in must therefore evaluate on `aarch64-darwin`;
Linux-only packages need a `lib.optionals pkgs.stdenv.hostPlatform.isLinux`
guard (see `ghostty.terminfo` in `config/common/home.nix`).

### Determinate Nix (NixOS hosts)

`flake.nix` applies `inputs.determinate.nixosModules.default` to every
`kind = "nixos"` profile, so `nix.package` is the `determinate` input's build,
not nixpkgs' — never set `nix.package` in a profile, it conflicts. That package
is served by `https://install.determinate.systems`, not `cache.nixos.org`, and
only the current stable build is kept there, so run
`nix flake update determinate` when the pin ages or the host compiles Nix from
source. A host's *first* switch onto Determinate needs the substituter passed on
the command line (see README) because `nix.settings` only applies after
activation; afterwards `determinate-nixd` owns `/etc/nix/nix.conf` and the
NixOS-generated settings land in `/etc/nix/nix.custom.conf`.

The `macos` profile is `kind = "home"`, so this module does not apply there —
Determinate Nix on that machine comes from the standalone installer.

### Reusable modules (`config/modules/`)

Standalone NixOS modules imported explicitly by profiles that need them:
- `boot-efi.nix` — EFI boot loader
- `locale-fr.nix` — French locale
- `openssh.nix` — SSH daemon
- `headless-display.nix` — virtual monitor for a machine with a GPU but no screen:
  Mesa plus a headless Sway as the `headless-display` user service, whose socket
  is always `WAYLAND_DISPLAY=headless` (homelab-1)
- `user-qt1-server.nix` — user account setup for server hosts
- `nix-settings.nix` — experimental features (always applied via `flake.nix`)
- `claude-code.nix` — overlays `pkgs.claude-code` with the `claude-code` flake
  input (`github:sadjow/claude-code-nix`, hourly upstream releases instead of
  the slower nixpkgs one) and adds its cachix substituter; also always applied
  via `flake.nix`, so every call site keeps using `pkgs.claude-code`

One file here is a **Home Manager** module, imported by
`config/common/home.nix` rather than a `configuration.nix`:
- `coding-ide.nix` — glue for the `coding` IDE, which lives in its own flake
  (see below). It imports `inputs.codide.homeModules.default`, hands it
  `pkgs.claude-code` (our overlay, so the repo ships one `claude` build) and
  points `programs.codingIde.nixd` at *this* flake's outputs. Every profile
  gets it through the shared base, and each profile's `home.nix` only sets
  `programs.codingIde.clipboardProvider` (`wsl` | `pbcopy` | `osc52` | `none`)
  for its host — that also gates the Linux-only `wl-clipboard` dependency,
  which only the `wsl` provider pulls in.

### Dev shells (`config/shells/`)

Shells for projects that carry no flake of their own, exposed as
`devShells.<linux system>.<name>` from `flake.nix`:
- `amicitia.nix` — builds and runs Amicitia on the virtual monitor above; that
  checkout loads it with a locally ignored `.envrc` (see README)

### The coding IDE lives in a separate flake

The `coding` IDE (yazi + zellij + nixvim) used to be `config/modules/coding-ide/`;
it is now the **CodIDE** flake (a sibling checkout, `../CodIDE`,
`github:Q-t1/CodIDE`), consumed as the `codide` input. It exports one Home
Manager module, `homeModules.default`, wired up here by
`config/modules/coding-ide.nix`.

Worth remembering:

- Editor changes — a plugin, a keymap, an LSP — are made in that repo, then
  pulled in with `nix flake update codide` and applied with a normal switch
  from here. To test uncommitted IDE work, add
  `--override-input codide path:/Users/quentin/Projects/CodIDE`.
- The module reads no `specialArgs`: it takes CodIDE's own inputs by closure
  and everything host-specific is an option under `programs.codingIde`
  (`clipboardProvider`, `claudeCode.{enable,package}`,
  `nixd.{nixpkgsExpr,options}`). Nothing there may assume this repo.
- `nixvim` is CodIDE's input now, not ours — don't reintroduce it here.
- `inputs.codide.inputs.{nixpkgs,home-manager,claude-code}.follows` keep one
  nixpkgs and one `claude` per host.
- Left alone, the module would pull its own `claude` straight from the
  `claude-code` flake (no overlay, no `allowUnfree` needed by the consumer);
  `config/modules/coding-ide.nix` overrides that with `pkgs.claude-code`, which
  is why the NixOS profiles still need `nixpkgs.config.allowUnfree = true`.

### Infrastructure lives in a separate flake

The microVM host layer, its guests and the services on them are **not in this
repo** — they are the `Qt1-Infrastructure` flake (a sibling checkout,
`../Qt1-Infrastructure`), consumed as the `qt1-infrastructure` input. This repo
only carries OS configuration.

homelab-1 imports `inputs.qt1-infrastructure.nixosModules.default` and enables
what it wants through `qt1.infra.*` options (see its `configuration.nix`):
`qt1.infra.microvmHost.enable` + `uplinkInterface` (the NIC name, the one OS
fact that layer needs), and `qt1.infra.guests.<name>.enable`. Everything there
is gated behind those options, so the import is inert until enabled.

Consequences worth remembering:

- Infrastructure changes are made in the other repo, then pulled in with
  `nix flake update qt1-infrastructure` and applied with a normal
  `nixos-rebuild switch --flake .#homelab-1` from here. To test uncommitted
  infra work, add
  `--override-input qt1-infrastructure path:/Users/quentin/Projects/Qt1-Infrastructure`.
- The `microvm` input belongs to that flake, not this one; its modules close
  over their own inputs and read no `inputs` specialArg, which is what keeps
  the two flakes independent. Don't reintroduce a `microvm` input here.
- `inputs.nixpkgs.follows` on the `qt1-infrastructure` input keeps one nixpkgs
  per host, so guests are built from the same revision as their host.
- The input is `github:Q-t1/Qt1-Infrastructure`. A relative `path:` input
  cannot be used — it would resolve inside this flake's store copy — so local
  infra work is tested with `--override-input`, not by changing the URL.

### The desktop host lives in a separate flake

Everything dedicated to the `desktop` workstation — its hardware, disko layout,
Secure Boot/TPM2 boot chain, GPU, audio, gaming, fonts, networking, its two
user accounts and the niri + DankMaterialShell session — is **not in this
repo**. It is the `configuration-manager` flake (a sibling checkout,
`../configuration-manager`, `github:Q-t1/Desktop`). This repo
only carries the layers every machine shares.

`config/profiles/desktop/` is therefore tiny:
`configuration.nix` imports `inputs.configuration-manager.nixosModules.default`
and sets `networking.hostName` + `system.stateVersion`; `home.nix` imports
`inputs.configuration-manager.homeModules.default` and picks the IDE's
clipboard provider.

Consequences worth remembering:

- Host changes are made in the other repo, then pulled in with
  `nix flake update configuration-manager` and applied with a normal
  `nixos-rebuild switch --flake .#desktop` from here. To test uncommitted work,
  add `--override-input configuration-manager path:/home/qt1/configuration-manager`.
- `disko`, `lanzaboote`, `dms`, `dank-greeter` and `niri-flake` belong to that
  flake, not this one; its modules close over their own inputs and read no `inputs` specialArg.
  Don't reintroduce those inputs here.
- `inputs.{nixpkgs,home-manager}.follows` keep one nixpkgs and one
  home-manager on that host.
- Unlike the other profiles, `desktop` has a **second user**: `cecile`. That
  flake's NixOS module declares her `home-manager.users.cecile` itself, since
  `mkNixos` here only wires Home Manager for `host.username`. She does *not*
  get `config/common/home.nix` — no shared shell base, no coding IDE.
- The input is `github:Q-t1/Desktop` — the repo was renamed on GitHub; the
  input keeps the `configuration-manager` name used throughout these docs and
  by the local checkout. As with the other sibling
  flakes, a relative `path:` input cannot be used — local work is tested with
  `--override-input`.

### Profile matrix

| Profile   | System         | Kind  | Notes                                      |
|-----------|----------------|-------|--------------------------------------------|
| wsl       | x86_64-linux   | nixos | WSL2, Docker, Zen Browser, bleu rootCA, Tailscale |
| macos     | aarch64-darwin | home  | Determinate Nix on macOS, user `quentin`; coding-ide |
| desktop   | x86_64-linux   | nixos | Workstation: Intel + NVIDIA, lanzaboote Secure Boot over TPM2-unlocked LUKS/LVM, niri + DankMaterialShell, Steam/gamescope; second user `cecile`; imports the configuration-manager flake |
| homelab-1 | x86_64-linux   | nixos | Bare-metal server: static IP 192.168.1.230 + DNS + SSH; coding-ide; virtual monitor for Amicitia development; gh; codex; Blender (used headless); imports the Qt1-Infrastructure flake (microVM host; headscale, caddy, caddy-internal, monitoring guests; crowdsec; tailnet member) |

### Special args available in all modules

- `inputs` — flake inputs (use for `inputs.zen-browser.homeModules.default`, etc.)
- `username` — `"qt1"`
- `profile` — the profile name string
- `system` — the system string (e.g. `"x86_64-linux"`)
- `kind` — `"nixos"` or `"home"`; used by `config/modules/coding-ide.nix` to
  point nixd at the right flake output for option completion
