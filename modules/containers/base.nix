# SPDX-FileCopyrightText: 2025 Harish Rajagopal <harish.rajagopals@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  inherit (builtins)
    attrNames
    filter
    hasAttr
    ;
  inherit (lib)
    concatMapAttrs
    mapAttrsToList
    mapAttrs'
    mkDefault
    mkIf
    mkMerge
    mkOption
    nameValuePair
    optionalString
    pipe
    types
    ;

  # Options for each container.
  containerOpts = {
    freeformType = types.attrs; # Allow using `containers.<name>` options automatically.
    options = {
      username = mkOption {
        description = "Username for the host user that is mapped to the container's root user";
        type = with types; nullOr str;
        default = null;
      };
      credentials = mkOption {
        description = "Attribute set of SOPS secrets to be loaded as the container's system credentials";
        type =
          with types;
          attrsOf (submodule {
            options = {
              name = mkOption {
                description = "The SOPS name of this credential";
                type = types.str;
              };
              sopsType = mkOption {
                description = "Whether this is a standard SOPS secret or a template";
                type = types.enum [
                  "secret"
                  "template"
                ];
                default = "secret";
              };
            };
          });
        default = { };
      };
      allowedPorts = {
        Tcp = mkOption {
          description = "List of TCP ports to which incoming connections are only allowed from certain containers";
          type = with types; listOf port;
          default = [ ];
        };
        Udp = mkOption {
          description = "List of UDP ports to which incoming connections are only allowed from certain containers";
          type = with types; listOf port;
          default = [ ];
        };
      };
      useMacvlan = lib.mkEnableOption "local network access for this container through a macvlan interface";
      # Same type as `containers.<name>.bindMounts`, so it can be passed through directly.
      dirMounts = mkOption {
        description = "An extra list of directories that is bound to the container, in the same format as `containers.<name>.bindMounts`";
        type =
          with types;
          attrsOf (submodule {
            options = {
              mountPoint = mkOption {
                description = "Mount point on the container file system.";
                type = str;
              };
              hostPath = mkOption {
                description = "Location of the host path to be mounted.";
                type = str;
              };
              isReadOnly = mkOption {
                description = "Determine whether the mounted path will be accessed in read-only mode.";
                type = bool;
                default = true;
              };
            };
          });
        default = { };
      };
    };
  };
in
{
  options.modules.containers = mkOption {
    description = "A set of NixOS container configurations with custom defaults";
    type = with types; attrsOf (submodule containerOpts);
    default = { };
  };

  config =
    let
      constants = import ../constants.nix lib;
      bridgeName = "br-containers";

      # Containers that have set a username.
      # Used to create host users/groups mapped to container root users
      containersWithUsernames = lib.filterAttrs (_: cfg: cfg.username != null) config.modules.containers;

      mkIfDefault = cond: value: mkIf cond (mkDefault value);
    in
    {
      containers = builtins.mapAttrs (
        name: cfg:
        # Merge such that the specified config can override defaults if needed.
        lib.mkMerge [
          (
            # Calculate default container config.
            let
              inBridge = hasAttr name constants.bridge;
              hasVeth = hasAttr name constants.veths;

              # The container's local IP addresses for this container's default network interface.
              localAddresses =
                if hasVeth then
                  if cfg.useMacvlan then null else constants.veths.${name}.local
                else
                  constants.bridge.${name};

              # The host's IP addresses for this container's default network interface.
              # Only for containers that have a veth pair.
              hostAddresses = if hasVeth && !cfg.useMacvlan then constants.veths.${name}.host else null;
            in
            {
              privateNetwork = mkDefault true;
              privateUsers = mkDefault (if cfg.username == null then "pick" else constants.uids.${cfg.username});
              autoStart = mkDefault true;

              hostBridge = mkIfDefault (!hasVeth) bridgeName;
              hostAddress = mkIfDefault (hostAddresses != null) hostAddresses.ip4;
              localAddress = mkIfDefault (localAddresses != null) (
                localAddresses.ip4 + (if hasVeth then "" else "/24")
              );
              macvlans = mkIfDefault cfg.useMacvlan [ config.networking.nat.externalInterface ];

              extraVeths =
                let
                  trimInterface =
                    iFace:
                    let
                      hashFile = pkgs.runCommand "trim-interface.sh" { nativeBuildInputs = [ pkgs.b3sum ]; } ''
                        echo -n '${iFace}' | b3sum --length 6 --no-names > $out
                      '';
                    in
                    lib.trim (builtins.readFile hashFile);
                in
                mkIf (hasVeth && inBridge) {
                  "vb-${trimInterface name}" = {
                    hostBridge = mkDefault bridgeName;
                    localAddress = mkDefault "${constants.bridge.${name}.ip4}/24";
                  };
                };

              bindMounts = cfg.dirMounts;

              extraFlags =
                let
                  # Convert a single hex character at a given index to the corresponding character
                  # in the UUID.
                  # This adds the UUID version (4) or the UUID variant depending on the index.
                  uuidImap =
                    i: char:
                    if i == 12 then
                      "4"
                    else if i == 16 then
                      pipe char [
                        lib.fromHexString
                        (builtins.bitAnd 3)
                        (builtins.bitOr 8)
                        lib.toHexString
                        lib.toLower
                      ]
                    else
                      char;

                  # Convert a container name (arbitrary string) deterministically to UUIDv4.
                  # This just hashes it with MD5 (since the hash is 128 bits, same as UUIDv4) and
                  # formats it to look like UUIDv4.
                  nameToUuid =
                    name:
                    pipe name [
                      (builtins.hashString "md5")
                      lib.stringToCharacters
                      (lib.concatImapStrings uuidImap)
                    ];
                in
                [
                  "--private-users-ownership=auto"
                  "--volatile=overlay"
                  "--link-journal=host"
                  "--uuid=${nameToUuid name}" # Make the machine ID deterministic.
                ]
                # Get the corresponding systemd-nspawn CLI flags for loading each SOPS secret as a
                # systemd credential.
                ++ mapAttrsToList (
                  credentialName: secret:
                  "--load-credential=${credentialName}:"
                  + (
                    if secret.sopsType == "secret" then
                      config.sops.secrets.${secret.name}.path
                    else
                      config.sops.templates.${secret.name}.path
                  )
                ) cfg.credentials;

              config =
                let
                  globalConfig = config;
                in
                { config, ... }:
                {
                  # XXX: Use local version of CrowdSec module.
                  imports = [ ../crowdsec/module.nix ];
                  disabledModules = [ "${inputs.nixpkgs}/nixos/modules/services/security/crowdsec" ];

                  networking =
                    let
                      defaultGateway = constants.bridge.${constants.gateways.${name} or ""} or null;
                      allowInternet = !hasVeth && defaultGateway != null;
                      listToSet = values: lib.concatStringsSep "," (map toString values);
                      ip4Addrs = listToSet (map (other: constants.bridge.${other}.ip4) constants.firewallOpen.${name});
                      applyAllowedPorts =
                        func:
                        lib.concatMapAttrsStringSep "\n"
                          (proto: protoPorts: optionalString (protoPorts != "") (func proto protoPorts))
                          {
                            tcp = listToSet cfg.allowedPorts.Tcp;
                            udp = listToSet cfg.allowedPorts.Udp;
                          };
                      blockedIp4Addrs =
                        let
                          toBlock = other: other != name && constants.gateways.${other} or null != name;
                        in
                        if hasVeth && inBridge then
                          pipe constants.bridge [
                            attrNames
                            (filter toBlock)
                            (map (x: constants.bridge.${x}.ip4))
                            listToSet
                          ]
                        else
                          "";
                    in
                    {
                      # Config for allowing internet through the bridge to another container
                      defaultGateway = mkIf allowInternet {
                        address = mkDefault defaultGateway.ip4;
                        interface = mkDefault "eth0";
                      };
                      nameservers = if allowInternet || hasVeth then constants.nameservers else [ ];

                      # Use systemd-networkd to configure network access through the macvlan
                      # interface.
                      useNetworkd = mkDefault cfg.useMacvlan;
                      interfaces = mkIf cfg.useMacvlan {
                        "mv-${globalConfig.networking.nat.externalInterface}".useDHCP = mkDefault true;
                      };
                      useHostResolvConf = !cfg.useMacvlan;

                      # Use nftables by default.
                      nftables.enable = mkDefault true;

                      # Allow incoming traffic only from containers listed in firewallOpen.
                      firewall.extraCommands = mkIf (!config.networking.nftables.enable) (
                        optionalString (blockedIp4Addrs != "") ''
                          iptables -A nixos-fw -s ${blockedIp4Addrs} -j nixos-fw-refuse
                        ''
                        + applyAllowedPorts (
                          proto: protoPorts:
                          ''
                            iptables -A nixos-fw -p ${proto} -s ${ip4Addrs} -m multiport --dports ${protoPorts} -j nixos-fw-accept
                          ''
                          + optionalString hasVeth ''
                            iptables -A nixos-fw -p ${proto} -i eth0 -m multiport --dports ${protoPorts} -j nixos-fw-accept
                          ''
                        )
                      );
                      firewall.extraInputRules = mkIf config.networking.nftables.enable (
                        applyAllowedPorts (
                          proto: protoPorts:
                          ''
                            ip saddr { ${ip4Addrs} } ${proto} dport { ${protoPorts} } accept
                          ''
                          + optionalString hasVeth ''
                            iifname eth0 ${proto} dport { ${protoPorts} } accept
                          ''
                        )
                      );

                      # Block IPs in gateways.
                      firewall.filterForward = mkIfDefault (blockedIp4Addrs != "") true;
                      firewall.extraForwardRules = mkIf (
                        config.networking.nftables.enable && blockedIp4Addrs != ""
                      ) "ip saddr { ${blockedIp4Addrs} } drop";
                    };

                  # Enable flakes so that we can debug inside containers via nix shell, nix run, etc.
                  nix.settings.experimental-features = [
                    "nix-command"
                    "flakes"
                  ];

                  nixpkgs.overlays = globalConfig.nixpkgs.overlays;

                  services.redis.package = mkDefault pkgs.valkey;

                  # Set a low reload time, to account for crashes on init:
                  # 1. The local API server crashes due to temporary networking issues.
                  # 2. The log processor crashes because it wants us to reload the config (after a
                  #    hub update).
                  systemd.services.crowdsec.serviceConfig.RestartSec = lib.mkForce 5;

                  services.crowdsec.settings.config.api.server.enable = mkDefault false;
                };
            }
          )
          # Delete custom options to prevent invalid option error.
          (removeAttrs cfg (attrNames containerOpts.options))
        ]
      ) config.modules.containers;

      # Only create bridge for containers if any containers use it.
      networking.bridges = mkIf (
        filter (name: hasAttr name constants.bridge) (attrNames config.modules.containers) != [ ]
      ) { ${bridgeName}.interfaces = [ ]; };

      systemd.services = mapAttrs' (
        name: cfg:
        nameValuePair "container@${name}" {
          serviceConfig = mkIf (hasAttr name constants.limits) (
            let
              limits = constants.limits.${name};
            in
            {
              MemoryHigh = mkIfDefault (limits ? memory) "${toString limits.memory}G";
              MemoryMax = mkIfDefault (limits ? memory) "${toString (limits.memory * 1.1)}G";
              CPUQuota = mkIfDefault (limits ? cpu) "${toString (limits.cpu * 100)}%";
            }
          );

          # Include hard dependencies from containerRequires, including bridges for bridge
          # containers.
          requires =
            map (name: "container@${name}.service") constants.containerRequires.${name} or [ ]
            ++ lib.optionals (hasAttr name constants.bridge) [ "${bridgeName}-netdev.service" ];

          # Include soft dependencies from containerWants, including the gateway container.
          wants = map (name: "container@${name}.service") (
            constants.containerWants.${name} or [ ]
            ++ lib.optionals (hasAttr name constants.gateways) [ constants.gateways.${name} ]
          );
        }
      ) config.modules.containers;

      sops =
        let
          # Get the SOPS config for a container name and a secret config.
          getSopsConfig =
            container: _: secret:
            let
              value.${secret.name}.restartUnits = mkDefault [ "container@${container}.service" ];
            in
            if secret.sopsType == "secret" then { secrets = value; } else { templates = value; };

          # Map an attribute set and use `lib.mkMerge` to merge them.
          # Unlike `lib.concatMapAttrs`, this can recursively merge instead of overwriting.
          mergeMapAttrs = func: attr: mkMerge (mapAttrsToList func attr);
        in
        # Iterate over all containers, and for each container, get all required SOPS configs as a
        # merged attribute set, then merge them all at the end.
        mergeMapAttrs (
          name: cfg: mergeMapAttrs (getSopsConfig name) cfg.credentials
        ) config.modules.containers;

      # Define users and their corresponding groups for containers that define the host username for
      # their root users.
      users.users = concatMapAttrs (_: cfg: {
        ${cfg.username} = {
          uid = constants.uids.${cfg.username};
          group = cfg.username;
          isSystemUser = true;
        };
      }) containersWithUsernames;

      users.groups = concatMapAttrs (_: cfg: {
        ${cfg.username}.gid = constants.uids.${cfg.username};
      }) containersWithUsernames; # Create groups with same names as users.

      # Create the required host dirs to bind mount, setting the container user + group if created.
      systemd.tmpfiles.settings = mapAttrs' (
        name: cfg:
        nameValuePair "10-container-${name}" (
          mapAttrs' (_: mnt: {
            name = mnt.hostPath;
            value.d = {
              mode = ":0700";
              user = ":${cfg.username}";
              group = ":${cfg.username}";
            };
          }) cfg.dirMounts
        )
      ) containersWithUsernames;
    };
}
