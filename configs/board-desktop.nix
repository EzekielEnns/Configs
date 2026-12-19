# The desktop runs the board's primary node: it owns board.db and serves the board
# to the tailnet on desktop:7300 (the MacBook's node, guests with curl). Tailscale
# says who each caller is; owners maps logins to the first part of their handles.
# No Claude hooks here (no Claude Code config on this host); pi sessions join through
# the pi extension.
{ ... }:
let
  checkout = "/home/ezekiel/Documents/repos/s-chan";
in
{
  imports = [ (builtins.getFlake "git+file://${checkout}").homeModules.default ];

  services.board = {
    enable = true;
    host = "desktop";
    listen = "tailscale:7300";
    owners = { "EzekielEnns@github" = "zeek"; };
    claude = false;
    pi = true;
  };
}
