# SPDX-FileCopyrightText: 2026 Harish Rajagopal <harish.rajagopals@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{ config, lib, ... }:
{
  options.modules.qbittorrent = {
    enable = lib.mkEnableOption "qBittorrent";
    dataDir = lib.mkOption {
      description = "The data directory path for qBittorrent";
      type = lib.types.str;
    };
  };

  config =
    let
      constants = import ../constants.nix lib;
    in
    lib.mkIf config.modules.qbittorrent.enable {
      sops.secrets."qui/qbit/hash" = { };
      sops.templates."qbittorrent/conf".content = ''
        [Preferences]
        WebUI\Password_PBKDF2=${config.sops.placeholder."qui/qbit/hash"}
        WebUI\Username=qui
      '';

      modules.containers.qbittorrent = {
        username = "qbittorrent";
        allowedPorts.Tcp = [ constants.ports.qbittorrent ];

        credentials.conf = {
          name = "qbittorrent/conf";
          sopsType = "template";
        };

        dirMounts.profile = {
          hostPath = config.modules.qbittorrent.dataDir;
          mountPoint = "/var/lib/qBittorrent/qBittorrent";
          isReadOnly = false;
        };

        config =
          { ... }:
          {
            networking.nat = {
              enable = true;
              internalInterfaces = [ "vb-*" ];
              externalInterface = "eth0";
            };

            services.qbittorrent = {
              enable = true;
              extraArgs = [ "--confirm-legal-notice" ];
              webuiPort = constants.ports.qbittorrent;
              configFile = "/run/credentials/qbittorrent.service/conf";
            };
            systemd.services.qbittorrent.serviceConfig.LoadCredential = [ "conf:conf" ];

            system.stateVersion = "26.05";
          };
      };
    };
}
