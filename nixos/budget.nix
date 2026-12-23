# Budget on the desktop: the container, its folders, HTTPS on the tailnet, and the right to
# restart it. Copy to nixos/budget.nix in the Configs repo and import it. See docs/deploy.md.
{ config, pkgs, ... }:
let
  port = "5195";
  tailscale = "${config.services.tailscale.package}/bin/tailscale";
in
{
  systemd.tmpfiles.rules = [
    # The database, owned by the user the container runs as.
    "d /var/lib/budget      0750 ezekiel users - -"
    # The keys, apart from the database so a copy of one never holds the other. Made empty here,
    # because the container will not start without the file.
    "d /var/lib/budget-keys 0700 root root - -"
    "f /var/lib/budget-keys/env 0600 root root - -"
  ];

  virtualisation.oci-containers.containers.budget = {
    image = "budget:latest"; # built on this machine by deploy/update.sh
    pull = "never";
    ports = [ "127.0.0.1:${port}:${port}" ];
    user = "1000:100"; # ezekiel, who owns /var/lib/budget
    volumes = [ "/var/lib/budget:/data" ];
    environmentFiles = [ "/var/lib/budget-keys/env" ];
    environment = {
      PORT = port;
      HOST = "0.0.0.0"; # inside the container; the host only listens on loopback
      TZ = "Canada/Mountain"; # the week starts on Monday in this zone
    };
  };

  # https://desktop.<tailnet>:5195, on the tailnet only.
  systemd.services.budget-https = {
    description = "Tailscale Serve HTTPS :${port} to budget";
    after = [ "tailscaled.service" "docker-budget.service" ];
    wants = [ "tailscaled.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStartPre = "${pkgs.bash}/bin/sh -c 'until ${tailscale} status >/dev/null 2>&1; do sleep 2; done'";
      TimeoutStartSec = 300;
      ExecStart = "${tailscale} serve --bg --https=${port} http://127.0.0.1:${port}";
      ExecStop = "${tailscale} serve --https=${port} off";
    };
  };

  # Lets deploy/update.sh restart this one unit without a password.
  security.sudo.extraRules = [
    {
      users = [ "ezekiel" ];
      commands = [
        {
          command = "/run/current-system/sw/bin/systemctl restart docker-budget";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];
}
