# SPDX-FileCopyrightText: 2025 Harish Rajagopal <harish.rajagopals@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{ config, lib, ... }:
{
  options.modules.crowdsec-lapi = {
    enable = lib.mkEnableOption "CrowdSec Local API server";
    dataDir = lib.mkOption {
      description = "Path to the directory to store CrowdSec info & credentials.";
      type = lib.types.str;
    };
  };
  config =
    let
      constants = import ../constants.nix lib;
    in
    lib.mkIf config.modules.crowdsec-lapi.enable {
      sops.secrets."crowdsec/postgres" = { };
      sops.templates."crowdsec/lapi-env".content = ''
        DB_PASSWORD=${config.sops.placeholder."crowdsec/postgres"}
      '';

      modules.containers.crowdsec-lapi = {
        allowedPorts.Tcp = [ constants.ports.crowdsec ];
        username = "crowdsec";

        credentials.env = {
          name = "crowdsec/lapi-env";
          sopsType = "template";
        };

        dirMounts.dataDir = {
          hostPath = config.modules.crowdsec-lapi.dataDir;
          mountPoint = "/var/lib/crowdsec";
          isReadOnly = false;
        };

        config =
          { ... }:
          {
            # Add secrets using an environment file.
            systemd.services.crowdsec.serviceConfig.EnvironmentFile = "/run/credentials/@system/env";

            services.crowdsec =
              let
                credentialsDir = "/var/lib/crowdsec/credentials";
              in
              {
                enable = true;
                autoUpdateService = true;
                name = "${config.networking.hostName}-lapi";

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
                    api.client.credentials_path = "${credentialsDir}/lapi.yaml";
                    api.server = {
                      enable = true;
                      listen_uri = "0.0.0.0:${toString constants.ports.crowdsec}";
                      online_client.credentials_path = "${credentialsDir}/capi.yaml";
                    };
                  };
                  console.enrollKeyFile = "${credentialsDir}/console.yaml";
                };
              };

            system.stateVersion = "25.05";
          };
      };
    };
}
