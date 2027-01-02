# Everything needed to build, run and check Amicitia (github:Q-t1/Amicitia).
# That repo's .envrc loads it; see the README, "homelab-1: Amicitia".
{
  lib,
  mkShell,
  rustup,
  pkg-config,
  python3,
  alsa-lib,
  libGL,
  libx11,
  libxcursor,
  libxi,
  libxkbcommon,
  libxrandr,
  udev,
  vulkan-loader,
  vulkan-tools,
  wayland,
  grim,
}:

mkShell {
  packages = [
    # rustup rather than a packaged toolchain: the repo pins its own version
    # in rust-toolchain.toml.
    rustup
    pkg-config
    # For the asset checks in art/characters/adventurer.
    (python3.withPackages (ps: [
      ps.numpy
      ps.pillow
    ]))
    grim
    vulkan-tools
  ];

  buildInputs = [
    alsa-lib
    libxkbcommon
    udev
    wayland
  ];

  # winit and wgpu open these at run time, so nothing links to them.
  LD_LIBRARY_PATH = lib.makeLibraryPath [
    libGL
    libx11
    libxcursor
    libxi
    libxkbcommon
    libxrandr
    vulkan-loader
    wayland
  ];

  # The virtual monitor of ../modules/headless-display.nix, unless this is a
  # session that already has a screen.
  shellHook = ''
    if [ -z "''${WAYLAND_DISPLAY-}''${DISPLAY-}" ]; then
      export WAYLAND_DISPLAY=headless
    fi
  '';
}
