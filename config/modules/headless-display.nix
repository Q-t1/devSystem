# A virtual monitor for a machine that has a GPU but no screen: graphical
# programs run on the real graphics card, and `grim` captures what they show.
#
# It is a headless Sway, run as a user service, whose Wayland socket always has
# the same name. Programs opt in with `WAYLAND_DISPLAY=headless` — it is
# deliberately not exported to every session, or terminal tools would take an
# SSH login for a desktop. The `amicitia` dev shell (../shells/amicitia.nix)
# sets it.
{
  lib,
  pkgs,
  username,
  ...
}:

let
  # Sway names its socket after the first free `wayland-N` and has no option
  # for it, so link a fixed name to whatever it picked. Only then is the
  # service up.
  ready = pkgs.writeShellScript "headless-display-ready" ''
    ${pkgs.coreutils}/bin/ln -sfn "$WAYLAND_DISPLAY" "$XDG_RUNTIME_DIR/headless"
    exec ${pkgs.systemd}/bin/systemd-notify --ready
  '';

  swayConfig = pkgs.writeText "headless-sway.conf" ''
    output HEADLESS-1 mode 1920x1080@60Hz
    default_border none
    default_floating_border none
    xwayland disable
    exec ${ready}
  '';
in
{
  # Mesa (RADV for Vulkan, radeonsi for EGL) under /run/opengl-driver.
  hardware.graphics.enable = true;

  environment.systemPackages = [ pkgs.grim ];

  # Up from boot on, and not stopped when the last SSH session ends.
  users.users.${username}.linger = true;

  systemd.user.services.headless-display = {
    description = "Virtual monitor (headless Sway)";
    wantedBy = [ "default.target" ];
    unitConfig.ConditionUser = username;
    # Sway hands `exec` lines to `sh`, which a unit does not have by default.
    path = [ pkgs.bash ];
    environment = {
      WLR_BACKENDS = "headless";
      WLR_RENDERER = "gles2";
      WLR_RENDER_DRM_DEVICE = "/dev/dri/renderD128";
    };
    serviceConfig = {
      Type = "notify";
      # The notification comes from a child of Sway.
      NotifyAccess = "all";
      ExecStart = "${lib.getExe pkgs.sway-unwrapped} --config ${swayConfig}";
      ExecStopPost = "${pkgs.coreutils}/bin/rm -f %t/headless";
      Restart = "on-failure";
      RestartSec = 2;
    };
  };
}
