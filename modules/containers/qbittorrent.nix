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
      modules.containers.qbittorrent = {
        username = "qbittorrent";
        allowedPorts.Tcp = [ constants.ports.qbittorrent ];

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
              serverConfig.Preferences.WebUI = {
                Username = "qui";
                # See https://codeberg.org/feathecutie/qbittorrent_password to generate this.
                Password_PBKDF2 = "@ByteArray(Nkvd5UY/aLnEiRKAnpPRAw==:N8UO4aTwZ9IGj1lA0+PO4c1FMNXt92X47v64gfxtYdAEIf68sEan+V1aM0h0jcKCF1vpe/f0N/bsA4S2xKzWmg==)";
              };
            };

            system.stateVersion = "26.05";
          };
      };
    };
}
