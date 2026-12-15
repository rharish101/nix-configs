# SPDX-FileCopyrightText: 2025 Harish Rajagopal <harish.rajagopals@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{
  config,
  inputs,
  lib,
  ...
}:
{
  options.modules.minecraft = {
    enable = lib.mkEnableOption "Minecraft servers";
    dataDir = lib.mkOption {
      description = "The Minecraft directory path";
      type = lib.types.str;
    };
  };
  config =
    let
      constants = import ../constants.nix lib;
      serverName = "EBG6 Minecraft server";
      serverPorts = {
        original = 5001;
      };
    in
    lib.mkIf config.modules.minecraft.enable {
      sops.secrets."minecraft/crowdsec" = { };
      sops.templates."minecraft/csec-creds".content = ''
        url: http://${constants.bridge.crowdsec-lapi.ip4}:${toString constants.ports.crowdsec}
        login: ${config.networking.hostName}-minecraft
        password: ${config.sops.placeholder."minecraft/crowdsec"}
      '';

      sops.templates."minecraft/env".content = ''
        VELOCITY_SECRET=${config.sops.placeholder."minecraft/velocity"}
      '';

      modules.containers.minecraft = {
        username = "minecraft";

        allowedPorts = {
          Tcp = [ constants.ports.minecraft ];
          Udp = [ constants.ports.minecraft ];
        };

        dirMounts.dataDir = {
          hostPath = config.modules.minecraft.dataDir;
          mountPoint = "/srv/minecraft";
          isReadOnly = false;
        };

        credentials = {
          csec-creds = {
            name = "minecraft/csec-creds";
            sopsType = "template";
          };
          velocity-secret.name = "minecraft/velocity";
          floodgate-secret.name = "minecraft/floodgate";
          env = {
            name = "minecraft/env";
            sopsType = "template";
          };
        };

        config =
          { pkgs, ... }:
          {
            imports = [ inputs.nix-minecraft.nixosModules.minecraft-servers ];
            nixpkgs.overlays = [ inputs.nix-minecraft.overlay ];
            nixpkgs.config.allowUnfreePredicate =
              pkg:
              builtins.elem (lib.getName pkg) [
                "minecraft-server"
              ];

            services.minecraft-servers = {
              enable = true;
              eula = true;
              environmentFile = "/run/credentials/@system/env";

              servers.proxy = {
                enable = true;
                package = pkgs.velocityServers.velocity.override { jre_headless = pkgs.jdk25_headless; };
                # Geyser dlopens a native library needing libcrypto.so.3; NixOS has no
                # global loader search path, so point the service at OpenSSL's lib dir.
                environment.LD_LIBRARY_PATH = "${pkgs.openssl.out}/lib";
                # Flags from: https://docs.papermc.io/velocity/getting-started/
                jvmOpts = ''
                  -Xms1G \
                  -Xmx1G \
                  -XX:+UseG1GC \
                  -XX:G1HeapRegionSize=4M \
                  -XX:+UnlockExperimentalVMOptions \
                  -XX:+ParallelRefProcEnabled \
                  -XX:+AlwaysPreTouch \
                  -XX:MaxInlineLevel=15 \
                  -DgeyserUdpPort=server
                '';
                symlinks = {
                  "plugins/Geyser.jar" = pkgs.fetchurl {
                    url = "https://download.geysermc.org/v2/projects/geyser/versions/latest/builds/latest/downloads/velocity";
                    name = "Geyser";
                    hash = "sha256-JifzYbrSjaP4zG5sipavwRvpecnOOJhxTsjEi8UmGmQ=";
                  };
                  "plugins/Floodgate.jar" = pkgs.fetchurl {
                    url = "https://download.geysermc.org/v2/projects/floodgate/versions/latest/builds/latest/downloads/velocity";
                    name = "Floodgate";
                    hash = "sha256-ZJg1Ai3jf/CSVfxibUv+e8KjuSbQew368fUeEr83AB0=";
                  };
                };
                files."velocity.toml".value = {
                  config-version = "2.7";
                  bind = "0.0.0.0:${toString constants.ports.minecraft}";
                  motd = serverName;
                  player-info-forwarding-mode = "modern";
                  forwarding-secret-file = "@CREDENTIALS_DIRECTORY@/velocity-secret";
                  servers = builtins.mapAttrs (_: port: "127.0.0.1:${toString port}") serverPorts // {
                    try = builtins.attrNames serverPorts;
                  };
                  forced-hosts = { }; # Unset the existing example hosts.
                  advanced.haproxy-protocol = true;
                };
                files."plugins/Geyser-Velocity/config.yml".value = {
                  java.auth-type = "floodgate";
                  advanced = {
                    java.use-haproxy-protocol = true;
                    bedrock.use-haproxy-protocol = true;
                  };
                };
                files."plugins/floodgate/config.yml".value = {
                  send-floodgate-data = true;
                };
              };

              servers.original = {
                enable = true;
                package = pkgs.minecraftServers.paper-26_3;
                # Aikar's flags.
                jvmOpts = with constants.limits.minecraft; ''
                  -Xms${toString (memory - 1)}G \
                  -Xmx${toString (memory - 1)}G \
                  -XX:+UseG1GC \
                  -XX:+ParallelRefProcEnabled \
                  -XX:MaxGCPauseMillis=200 \
                  -XX:+UnlockExperimentalVMOptions \
                  -XX:+DisableExplicitGC \
                  -XX:+AlwaysPreTouch \
                  -XX:G1NewSizePercent=30 \
                  -XX:G1MaxNewSizePercent=40 \
                  -XX:G1HeapRegionSize=8M \
                  -XX:G1ReservePercent=20 \
                  -XX:G1HeapWastePercent=5 \
                  -XX:G1MixedGCCountTarget=4 \
                  -XX:InitiatingHeapOccupancyPercent=15 \
                  -XX:G1MixedGCLiveThresholdPercent=90 \
                  -XX:G1RSetUpdatingPauseTimePercent=5 \
                  -XX:SurvivorRatio=32 \
                  -XX:+PerfDisableSharedMem \
                  -XX:MaxTenuringThreshold=1 \
                  -Dusing.aikars.flags=https://mcflags.emc.gs \
                  -Daikars.new.flags=true
                '';
                serverProperties = {
                  server-name = serverName;
                  difficulty = "normal";
                  view-distance = 50;
                  max-world-size = 29999984;
                  spawn-protection = 0;
                  white-list = true;
                  server-ip = "127.0.0.1"; # Only needs to be accessible by Velocity
                  server-port = serverPorts.original;
                  online-mode = false; # Velocity does this for us.
                };
                symlinks = {
                  "plugins/Floodgate.jar" = pkgs.fetchurl {
                    url = "https://download.geysermc.org/v2/projects/floodgate/versions/latest/builds/latest/downloads/spigot";
                    name = "Floodgate";
                    hash = "sha256-IVcK/5zhfWmDko6FUnd3YOHt5QUAJrBMaGsK4RLm/X4=";
                  };
                };
                files."config/paper-global.yml".value.proxies.velocity = {
                  enabled = true;
                  secret = "@VELOCITY_SECRET@";
                };
              };
            };
            systemd.services = {
              minecraft-server-proxy = {
                preStart = "ln -sfn $CREDENTIALS_DIRECTORY/floodgate-secret /srv/minecraft/proxy/plugins/floodgate/key.pem";
                serviceConfig.LoadCredential = [
                  "velocity-secret:velocity-secret"
                  "floodgate-secret:floodgate-secret"
                ];
              };
              minecraft-server-original = {
                serviceConfig.LoadCredential = [ "floodgate-secret:floodgate-secret" ];
                preStart = "ln -sfn $CREDENTIALS_DIRECTORY/floodgate-secret /srv/minecraft/original/plugins/floodgate/key.pem";
              };
            };

            services.crowdsec = lib.mkIf config.modules.crowdsec-lapi.enable {
              enable = true;
              autoUpdateService = true;
              name = "${config.networking.hostName}-minecraft";
              hub.collections = [ "crowdsecurity/linux" ];

              settings = {
                acquisitions = [
                  {
                    source = "file";
                    # Since log lines don't have any dates in them, CrowdSec will lump all events
                    # in the same day. Thus, to avoid unwanted collisions across different logs
                    # (each log gzip is for a different run on a different day), just parse the
                    # latest log.
                    filenames = [ "/srv/minecraft/*/logs/latest.log" ];
                    labels.type = "minecraft";
                    use_time_machine = true;
                  }
                ];
                scenarios = [ (import ../crowdsec/scenarios/minecraft.nix) ];
                parsers.s01Parse = [ (import ../crowdsec/parsers/minecraft.nix) ];
                config.api.client.credentials_path = "\${CREDENTIALS_DIRECTORY}/csec-creds";
              };
            };
            systemd.services.crowdsec-setup.serviceConfig.LoadCredential = [ "csec-creds:csec-creds" ];
            systemd.services.crowdsec.serviceConfig = {
              LoadCredential = [ "csec-creds:csec-creds" ];
              SupplementaryGroups = [ "minecraft" ];
            };

            system.stateVersion = "25.05";
          };
      };
    };
}
