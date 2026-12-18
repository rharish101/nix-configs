# SPDX-FileCopyrightText: 2025 Harish Rajagopal <harish.rajagopals@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{ config, lib, ... }:
{
  options.modules.crowdsec-lapi = {
    enable = lib.mkEnableOption "CrowdSec Local API server";
    dataDir = lib.mkOption {
      description = "Path to the directory to store CrowdSec data and state.";
      type = lib.types.str;
    };
  };
  config =
    let
      constants = import ../constants.nix lib;
      lapiUri = "0.0.0.0:${toString constants.ports.crowdsec}";
      lapiName = "${config.networking.hostName}-lapi";
    in
    lib.mkIf config.modules.crowdsec-lapi.enable {
      sops.secrets."crowdsec/lapi" = { };
      sops.secrets."crowdsec/postgres" = { };

      sops.templates."crowdsec/lapi-creds".content = ''
        url: http://${lapiUri}
        login: ${lapiName}
        password: ${config.sops.placeholder."crowdsec/lapi"}
      '';
      sops.templates."crowdsec/lapi-env".content = ''
        DB_PASSWORD=${config.sops.placeholder."crowdsec/postgres"}
      '';

      modules.containers.crowdsec-lapi = {
        allowedPorts.Tcp = [ constants.ports.crowdsec ];
        username = "crowdsec";

        credentials = {
          console.name = "crowdsec/console";
          capi.name = "crowdsec/capi";
          lapi = {
            name = "crowdsec/lapi-creds";
            sopsType = "template";
          };
          env = {
            name = "crowdsec/lapi-env";
            sopsType = "template";
          };
        };

        dirMounts.dataDir = {
          hostPath = config.modules.crowdsec-lapi.dataDir;
          mountPoint = "/var/lib/crowdsec";
          isReadOnly = false;
        };

        config =
          { ... }:
          {
            services.crowdsec = {
              enable = true;
              autoUpdateService = true;
              name = lapiName;

              settings = {
                config = {
                  db_config = {
                    type = "postgresql";
                    user = "crowdsec";
                    password = "\${DB_PASSWORD}";
                    db_name = "crowdsec";
                    host = constants.bridge.postgres.ip4;
                    port = constants.ports.postgres;
                  };
                  api.client.credentials_path = "\${CREDENTIALS_DIRECTORY}/lapi";
                  api.server = {
                    enable = true;
                    listen_uri = lapiUri;
                    online_client.credentials_path = "\${CREDENTIALS_DIRECTORY}/capi";
                  };
                };
                console.enrollKeyFile = "/run/credentials/@system/console";
              };
            };
            systemd.services.crowdsec-setup.serviceConfig.LoadCredential = [
              "capi:capi"
              "lapi:lapi"
            ];
            systemd.services.crowdsec.serviceConfig = {
              EnvironmentFile = "/run/credentials/@system/env";
              LoadCredential = [
                "capi:capi"
                "lapi:lapi"
              ];
            };

            system.stateVersion = "25.05";
          };
      };
    };
}
