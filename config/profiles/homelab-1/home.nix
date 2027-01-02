{ pkgs, ... }:

{
  # The `coding` IDE's clipboard (config/common/home.nix imports the IDE). This
  # host is headless and only ever reached over SSH, so the clipboard goes
  # through OSC 52 terminal escapes — the copy lands in the clipboard of
  # whatever terminal is driving the session, not on the server.
  programs.codingIde.clipboardProvider = "osc52";

  # Loads a project's dev shell on `cd`, e.g. the one for Amicitia.
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  };

  # GitHub CLI. Also git's credential helper for github.com over HTTPS, once
  # `gh auth login` has been run.
  programs.gh.enable = true;

  home.packages = [
    # Blender, for scripts and renders without a window: `blender --background`.
    pkgs.blender
    # OpenAI's coding agent, `codex`.
    pkgs.codex
  ];
}
