# SPDX-FileCopyrightText: 2026 Harish Rajagopal <harish.rajagopals@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{ config, lib, ... }:
{
  options.modules.lidarr = {
    enable = lib.mkEnableOption "Lidarr";
    dataDir = lib.mkOption {
      description = "The data directory path for Lidarr";
      type = lib.types.str;
    };
    downloadDir = lib.mkOption {
      description = "The directory path where the download client downloads media";
      type = lib.types.str;
    };
    mediaDirs = lib.mkOption {
      description = "The directories where media is to be saved and managed by Lidarr";
      type = with lib.types; attrsOf str;
      default = { };
    };
  };

  config =
    let
      constants = import ../constants.nix lib;
    in
    lib.mkIf config.modules.lidarr.enable {
      sops.secrets."lidarr/postgres" = { };
      sops.secrets."lidarr/api-key" = { };
      sops.templates."lidarr/env".content = ''
        LIDARR__POSTGRES__PASSWORD=${config.sops.placeholder."lidarr/postgres"}
        LIDARR__AUTH__APIKEY=${config.sops.placeholder."lidarr/api-key"}
      '';

      modules.containers.lidarr = {
        allowedPorts.Tcp = [ constants.ports.lidarr ];
        username = "lidarr";

        credentials.env = {
          name = "lidarr/env";
          sopsType = "template";
        };

        dirMounts.data = {
          hostPath = config.modules.lidarr.dataDir;
          mountPoint = "/var/lib/lidarr/.config/Lidarr";
          isReadOnly = false;
        };
        bindMounts =
          with config.modules.lidarr;
          {
            downloads = {
              hostPath = downloadDir;
              mountPoint = "/var/lib/qBittorrent/qBittorrent/downloads";
            };
          }
          // builtins.mapAttrs (name: dir: {
            hostPath = dir;
            mountPoint = "/data/${name}";
            isReadOnly = false;
          }) mediaDirs;

        config =
          { pkgs, ... }:
          let
            # Custom Lidarr script to add ReplayGain 2.0 tags to albums.
            rsgainLidarrScript = pkgs.writeShellApplication {
              name = "lidarr-rsgain";
              # Put rsgain on the script's PATH, while avoiding exposure to the
              # Lidarr service.
              runtimeInputs = [ pkgs.rsgain ];
              # `lidarr_*` are environment variables set by Lidarr at runtime, and
              # word-splitting `$lidarr_addedtrackpaths` is intentional (IFS='|'), so
              # exclude these shellcheck findings from the default checkPhase.
              excludeShellChecks = [
                "SC2154"
                "SC2086"
              ];
              text = ''
                case "$lidarr_eventtype" in
                Test)
                  echo "Test event: skipping ReplayGain tagging..."
                  exit 0
                  ;;
                AlbumDownload)
                  ;;
                *)
                  echo "Unknown event type: $lidarr_eventtype" >&2
                  exit 1
                  ;;
                esac

                track_dir=""
                old_ifs=$IFS
                IFS='|'
                for path in $lidarr_addedtrackpaths; do
                  dir=$(dirname "$path")
                  if [ -z "$track_dir" ]; then
                    track_dir=$dir
                  elif [ "$dir" != "$track_dir" ]; then
                    echo "Tracks from more than one directory: $track_dir vs $dir" >&2
                    exit 2
                  fi
                done
                IFS=$old_ifs

                echo "Performing ReplayGain tagging for: $track_dir ..."
                rsgain easy "$track_dir"
              '';
            };
          in
          {
            services.lidarr = {
              enable = true;
              environmentFiles = [ "/run/credentials/@system/env" ];
              settings = {
                log.dbenabled = false;
                postgres = {
                  host = constants.bridge.postgres.ip4;
                  port = constants.ports.postgres;
                  user = "lidarr";
                  maindb = "lidarr";
                };
                server = {
                  urlbase = "/music";
                  bindaddress = "*";
                  port = constants.ports.lidarr;
                };
              };
            };

            # Install custom Lidarr scripts at the stable path
            # /run/current-system/sw/bin/<script-name>. Store paths would change
            # on updates, so this stable path can be used in Lidarr's Custom
            # Scripts UI, which takes an absolute path (no PATH lookup).
            environment.defaultPackages = [ rsgainLidarrScript ];

            system.stateVersion = "26.05";
          };
      };
    };
}
