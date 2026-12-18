# SPDX-FileCopyrightText: 2026 Harish Rajagopal <harish.rajagopals@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{ config, lib, ... }:
{
  options.modules.bazarr = {
    enable = lib.mkEnableOption "Bazarr";
    dataDir = lib.mkOption {
      description = "The data directory path for Bazarr";
      type = lib.types.str;
    };
    mediaDirs = lib.mkOption {
      description = "The directories where media is to be saved and managed by Bazarr";
      type = with lib.types; attrsOf str;
      default = { };
    };
  };

  config =
    let
      constants = import ../constants.nix lib;
    in
    lib.mkIf config.modules.bazarr.enable {
      sops.secrets."bazarr/postgres" = { };
      sops.templates."bazarr/env".content = ''
        POSTGRES_PASSWORD=${config.sops.placeholder."bazarr/postgres"}
      '';

      modules.containers.bazarr = {
        allowedPorts.Tcp = [ constants.ports.bazarr ];
        username = "bazarr";

        credentials = {
          env = {
            name = "bazarr/env";
            sopsType = "template";
          };
          radarr.name = "radarr/api-key";
          sonarr.name = "sonarr/api-key";
        };

        dirMounts.data = {
          hostPath = config.modules.bazarr.dataDir;
          mountPoint = "/var/lib/bazarr";
          isReadOnly = false;
        };
        bindMounts = builtins.mapAttrs (name: dir: {
          hostPath = dir;
          mountPoint = "/data/${name}";
          isReadOnly = false;
        }) config.modules.bazarr.mediaDirs;

        config =
          { ... }:
          {
            services.bazarr = {
              enable = true;
              settings = {
                backup.frequency = "Manually";
                general = {
                  base_url = "/subs";
                  hostname = with constants.domain; "${subdomains.arr}.${domain}";
                  port = constants.ports.bazarr;
                  use_radarr = true;
                  use_sonarr = true;
                };
                radarr = {
                  base_url = "/movies";
                  ip = constants.bridge.radarr.ip4;
                  port = constants.ports.radarr;
                  apikey._secret = "/run/credentials/@system/radarr";
                };
                sonarr = {
                  base_url = "/shows";
                  ip = constants.bridge.sonarr.ip4;
                  port = constants.ports.sonarr;
                  apikey._secret = "/run/credentials/@system/sonarr";
                };
              };
            };
            systemd.services.bazarr = {
              environment = {
                POSTGRES_DATABASE = "bazarr";
                POSTGRES_ENABLED = "true";
                POSTGRES_HOST = constants.bridge.postgres.ip4;
                POSTGRES_PORT = toString constants.ports.postgres;
                POSTGRES_USERNAME = "bazarr";
              };
              serviceConfig.EnvironmentFile = [ "/run/credentials/@system/env" ];
            };

            system.stateVersion = "26.05";
          };
      };
    };
}
