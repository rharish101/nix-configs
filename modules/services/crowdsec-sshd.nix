# SPDX-FileCopyrightText: 2025 Harish Rajagopal <harish.rajagopals@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{ config, lib, ... }:
{
  options.modules.crowdsec-sshd = {
    enable = lib.mkEnableOption "CrowdSec SSH log processor";
    secrets.credFile = lib.mkOption {
      description = "Path to the CrowdSec Local API credentials file";
      type = lib.types.str;
    };
  };
  config = lib.mkIf config.modules.crowdsec-sshd.enable {
    sops.secrets."crowdsec/passwords/sshd" = { };
    sops.templates."crowdsec/sshd-creds" =
      let
        constants = import ../constants.nix lib;
      in
      {
        content = ''
          url: http://${constants.veths.caddy-wg-server.local.ip4}:${toString constants.ports.crowdsec}
          login: ${config.networking.hostName}-sshd
          password: ${config.sops.placeholder."crowdsec/passwords/sshd"}
        '';
        restartUnits = [ "crowdsec.service" ];
      };

    services.crowdsec = {
      enable = true;
      autoUpdateService = true;
      name = "${config.networking.hostName}-sshd";
      hub.collections = [ "crowdsecurity/linux" ];

      settings = {
        acquisitions = [
          {
            source = "journalctl";
            journalctl_filter = [ "_SYSTEMD_UNIT=sshd.service" ];
            labels.type = "syslog";
            use_time_machine = true;
          }
        ];
        config.api.client.credentials_path = "\${CREDENTIALS_DIRECTORY}/csec-creds";
      };
    };
    systemd.services.crowdsec-setup.serviceConfig.LoadCredential = [
      "csec-creds:${config.sops.templates."crowdsec/sshd-creds".path}"
    ];
    systemd.services.crowdsec.serviceConfig.LoadCredential = [
      "csec-creds:${config.sops.templates."crowdsec/sshd-creds".path}"
    ];
  };
}
