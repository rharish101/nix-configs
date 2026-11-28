# SPDX-FileCopyrightText: 2025 Harish Rajagopal <harish.rajagopals@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{ config, lib, ... }:
{
  options.modules.collabora.enable = lib.mkEnableOption "Collabora Online";
  config =
    let
      constants = import ../constants.nix lib;
    in
    lib.mkIf config.modules.collabora.enable {
      modules.containers.collabora = {
        allowedPorts.Tcp = [ constants.ports.collabora ];

        config =
          { pkgs, ... }:
          {
            nixpkgs.config.permittedInsecurePackages = [ "libreoffice-25.04.9-4" ];

            services.collabora-online = {
              enable = true;
              port = constants.ports.collabora;
              # Collabora needs an SSH key pair INSIDE the package directories. So manually
              # generate them in the build process. See:
              # https://github.com/NixOS/nixpkgs/issues/459596
              package = pkgs.collabora-online.overrideAttrs (old: {
                postInstall = old.postInstall + ''
                  ${lib.getExe' pkgs.openssh "ssh-keygen"} -t rsa -N "" -m PEM -f $out/etc/coolwsd/proof_key
                '';
              });
              settings = {
                user_interface.mode = "tabbed";
                ssl = {
                  enable = false;
                  termination = true;
                };
                storage.wopi.host = with constants.domain; "https://${subdomains.opencloud}.${domain}";
                per_document.max_concurrency = constants.limits.collabora.cpu;
              };
            };

            system.stateVersion = "25.11";
          };
      };
    };
}
