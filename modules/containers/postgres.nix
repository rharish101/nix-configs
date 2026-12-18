# SPDX-FileCopyrightText: 2025 Harish Rajagopal <harish.rajagopals@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{ config, lib, ... }:
{
  options.modules.postgres = {
    enable = lib.mkEnableOption "PostgreSQL server";
    dataDir = lib.mkOption {
      description = "The PostgreSQL directory path";
      type = lib.types.str;
      default = "/var/lib/postgresql";
    };
    backupDir = lib.mkOption {
      description = "The path where to save PostgreSQL backups";
      type = lib.types.str;
    };
  };
  config =
    let
      inherit (lib) mkIf optionalString;
      constants = import ../constants.nix lib;
    in
    mkIf config.modules.postgres.enable {
      # PostgreSQL script to set user passwords to those in SOPS
      sops.templates."postgres/pwd-setup".content =
        let
          pwdStatement =
            user: secret:
            optionalString (secret != "")
              ''ALTER ROLE "${user}" PASSWORD '${config.sops.placeholder.${secret}}';'';
          secrets = {
            authelia = optionalString config.modules.authelia.enable "authelia/postgres";
            bazarr = optionalString config.modules.bazarr.enable "bazarr/postgres";
            bookorbit = optionalString config.modules.bookorbit.enable "bookorbit/postgres";
            crowdsec = optionalString config.modules.crowdsec-lapi.enable "crowdsec/postgres";
            dilbert = optionalString config.modules.dilbert.enable "dilbert/postgres";
            immich = optionalString config.modules.immich.enable "immich/postgres";
            lidarr = optionalString config.modules.lidarr.enable "lidarr/postgres";
            lldap = optionalString config.modules.lldap.enable "lldap/db";
            prowlarr = optionalString config.modules.prowlarr.enable "prowlarr/postgres";
            qui = optionalString config.modules.qui.enable "qui/postgres";
            radarr = optionalString config.modules.radarr.enable "radarr/postgres";
            sonarr = optionalString config.modules.sonarr.enable "sonarr/postgres";
            tandoor = optionalString config.modules.tandoor.enable "tandoor/postgres";
            vaultwarden = optionalString config.modules.vaultwarden.enable "vaultwarden/postgres";
          };
        in
        lib.concatMapAttrsStringSep "\n" pwdStatement secrets;

      modules.containers.postgres = {
        allowedPorts.Tcp = [ constants.ports.postgres ];
        username = "postgres";

        credentials.pwd-setup = {
          name = "postgres/pwd-setup";
          sopsType = "template";
        };

        dirMounts = with config.modules.postgres; {
          backupDir = {
            hostPath = backupDir;
            mountPoint = "/var/backup/postgresql";
            isReadOnly = false;
          };
          dataDir = {
            hostPath = dataDir;
            mountPoint = "/var/lib/postgresql";
            isReadOnly = false;
          };
        };

        config =
          { ... }:
          {
            services.postgresql = {
              enable = true;
              enableTCPIP = true;
              settings.port = constants.ports.postgres;

              # Have to manually allow these hosts to connect.
              authentication = with constants.bridge; ''
                host sameuser authelia    ${authelia.ip4}/32      scram-sha-256
                host sameuser bazarr      ${bazarr.ip4}/32        scram-sha-256
                host sameuser bookorbit   ${bookorbit.ip4}/32     scram-sha-256
                host sameuser crowdsec    ${crowdsec-lapi.ip4}/32 scram-sha-256
                host sameuser dilbert     ${dilbert.ip4}/32       scram-sha-256
                host sameuser immich      ${immich.ip4}/32        scram-sha-256
                host sameuser lidarr      ${lidarr.ip4}/32        scram-sha-256
                host sameuser lldap       ${lldap.ip4}/32         scram-sha-256
                host sameuser prowlarr    ${prowlarr.ip4}/32      scram-sha-256
                host sameuser qui         ${qui.ip4}/32           scram-sha-256
                host sameuser radarr      ${radarr.ip4}/32        scram-sha-256
                host sameuser sonarr      ${sonarr.ip4}/32        scram-sha-256
                host sameuser tandoor     ${tandoor.ip4}/32       scram-sha-256
                host sameuser vaultwarden ${vaultwarden.ip4}/32   scram-sha-256
              '';

              ensureUsers = [
                (mkIf config.modules.authelia.enable {
                  name = "authelia";
                  ensureDBOwnership = true;
                })
                (mkIf config.modules.bazarr.enable {
                  name = "bazarr";
                  ensureDBOwnership = true;
                })
                (mkIf config.modules.bookorbit.enable {
                  name = "bookorbit";
                  ensureDBOwnership = true;
                })
                (mkIf config.modules.crowdsec-lapi.enable {
                  name = "crowdsec";
                  ensureDBOwnership = true;
                })
                (mkIf config.modules.dilbert.enable { name = "dilbert"; }) # read-only
                (mkIf config.modules.immich.enable {
                  name = "immich";
                  ensureDBOwnership = true;
                })
                (mkIf config.modules.lidarr.enable {
                  name = "lidarr";
                  ensureDBOwnership = true;
                })
                (mkIf config.modules.lldap.enable {
                  name = "lldap";
                  ensureDBOwnership = true;
                })
                (mkIf config.modules.prowlarr.enable {
                  name = "prowlarr";
                  ensureDBOwnership = true;
                })
                (mkIf config.modules.qui.enable {
                  name = "qui";
                  ensureDBOwnership = true;
                })
                (mkIf config.modules.radarr.enable {
                  name = "radarr";
                  ensureDBOwnership = true;
                })
                (mkIf config.modules.sonarr.enable {
                  name = "sonarr";
                  ensureDBOwnership = true;
                })
                (mkIf config.modules.tandoor.enable {
                  name = "tandoor";
                  ensureDBOwnership = true;
                })
                (mkIf config.modules.vaultwarden.enable {
                  name = "vaultwarden";
                  ensureDBOwnership = true;
                })
              ];

              ensureDatabases = [
                (mkIf config.modules.authelia.enable "authelia")
                (mkIf config.modules.bazarr.enable "bazarr")
                (mkIf config.modules.bookorbit.enable "bookorbit")
                (mkIf config.modules.crowdsec-lapi.enable "crowdsec")
                (mkIf config.modules.dilbert.enable "dilbert")
                (mkIf config.modules.immich.enable "immich")
                (mkIf config.modules.lidarr.enable "lidarr")
                (mkIf config.modules.lldap.enable "lldap")
                (mkIf config.modules.prowlarr.enable "prowlarr")
                (mkIf config.modules.qui.enable "qui")
                (mkIf config.modules.radarr.enable "radarr")
                (mkIf config.modules.sonarr.enable "sonarr")
                (mkIf config.modules.tandoor.enable "tandoor")
                (mkIf config.modules.vaultwarden.enable "vaultwarden")
              ];

              # Install VectorChord, which is necessary for Immich.
              extensions =
                ps: with ps; [
                  vectorchord
                  pgvector
                ];
              settings.shared_preload_libraries = [ "vchord" ];
            };
            systemd.services.postgresql-setup = {
              # Append to existing setup script to set up passwords.
              script = ''
                psql -tAf "$CREDENTIALS_DIRECTORY/pwd-setup" -d postgres
              '';
              serviceConfig.LoadCredential = [ "pwd-setup:pwd-setup" ];
            };

            services.postgresqlBackup = {
              enable = true;
              compression = "zstd";
              compressionLevel = 3;
            };

            system.stateVersion = "25.05";
          };
      };
    };
}
