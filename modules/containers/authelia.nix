# SPDX-FileCopyrightText: 2025 Harish Rajagopal <harish.rajagopals@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{ config, lib, ... }:
{
  options.modules.authelia = {
    enable = lib.mkEnableOption "Authelia";
    redisDir = lib.mkOption {
      description = "The directory where to persist the Redis RDB file";
      type = lib.types.str;
      default = "";
    };
  };

  config =
    let
      constants = import ../constants.nix lib;
      # Maps client human-names (not IDs) to sops-nix paths to their OIDC client secret hashes.
      clientSecrets = {
        bookorbit = "bookorbit/oidc/hash";
        immich = "immich/oidc/hash";
        jellyfin = "jellyfin/oidc/hash";
        qui = "qui/oidc/hash";
        tandoor = "tandoor/oidc/hash";
        vaultwarden = "vaultwarden/oidc/hash";
      };
    in
    lib.mkIf config.modules.authelia.enable {
      sops.secrets."authelia/crowdsec" = { };
      sops.templates."authelia/csec-creds".content = ''
        url: http://${constants.bridge.crowdsec-lapi.ip4}:${toString constants.ports.crowdsec}
        login: ${config.networking.hostName}-authelia
        password: ${config.sops.placeholder."authelia/crowdsec"}
      '';

      modules.containers.authelia = {
        allowedPorts.Tcp = [ constants.ports.authelia ];
        username = "authelia";

        dirMounts.redis =
          with config.modules.authelia;
          lib.mkIf (redisDir != "") {
            hostPath = "${redisDir}";
            mountPoint = "/var/lib/redis-authelia";
            isReadOnly = false;
          };

        credentials = {
          csec-creds = {
            name = "authelia/csec-creds";
            sopsType = "template";
          };
          jwt.name = "authelia/jwt";
          ldap-pass.name = "authelia/ldap";
          oidc-hmac.name = "authelia/oidc-hmac";
          oidc-jwks.name = "authelia/oidc-jwks";
          pg-pass.name = "authelia/postgres";
          sess.name = "authelia/session";
          smtp.name = "authelia/smtp";
          storage-enc.name = "authelia/storage";
        }
        // lib.mapAttrs' (
          name: secret:
          lib.nameValuePair "client-${name}" {
            name = secret;
          }
        ) clientSecrets;

        config =
          let
            globalConfig = config;
            getClientSecret =
              secret: ''{{ mustEnv "CREDENTIALS_DIRECTORY" | printf "%s/client-${secret}" | secret }}'';
          in
          { config, ... }:
          {
            services.authelia.instances.main = with globalConfig.modules.authelia; {
              enable = true;
              secrets = builtins.mapAttrs (_: fileName: "/run/credentials/@system/${fileName}") {
                jwtSecretFile = "jwt";
                oidcHmacSecretFile = "oidc-hmac";
                oidcIssuerPrivateKeyFile = "oidc-jwks";
                sessionSecretFile = "sess";
                storageEncryptionKeyFile = "storage-enc";
              };
              settings = with constants.domain; {
                default_2fa_method = "totp";
                theme = "auto";
                server = {
                  address = "tcp://:${toString constants.ports.authelia}/";
                  endpoints.authz.forward-auth.implementation = "ForwardAuth";
                };
                authentication_backend.ldap = {
                  address = "ldap://${constants.bridge.lldap.ip4}:${toString constants.ports.lldap}";
                  implementation = "lldap";
                  base_dn = ldapBaseDn;
                  user = "uid=authelia,ou=people,${ldapBaseDn}";
                };
                storage.postgres = {
                  address = "tcp://${constants.bridge.postgres.ip4}:${toString constants.ports.postgres}";
                  database = "authelia";
                  username = "authelia";
                };
                session = {
                  redis.host = config.services.redis.servers.authelia.unixSocket;
                  cookies = [
                    {
                      domain = domain;
                      authelia_url = "https://${subdomains.authelia}.${domain}";
                    }
                  ];
                };
                notifier.smtp = with constants.smtp; {
                  address = "submission://${host}:${toString port}";
                  username = username;
                  sender = "Authelia <${subdomains.authelia}@${domain}>";
                };
                access_control.rules = [
                  {
                    domain = "${subdomains.bentopdf}.${domain}";
                    policy = "two_factor";
                    subject = [ "group:bentopdf" ];
                  }
                  {
                    domain = "${subdomains.arr}.${domain}";
                    policy = "two_factor";
                    subject = [ "group:arr-users" ];
                  }
                ];
                webauthn = {
                  enable_passkey_login = true;
                  # XXX: Needed to mark passkeys as two factors.
                  experimental_enable_passkey_uv_two_factors = true;
                };
                identity_providers.oidc = {
                  lifespans.refresh_token = "1 week";
                  authorization_policies = {
                    qui = {
                      default_policy = "deny";
                      rules = [ { subject = "group:qui-users"; } ];
                    };
                    tandoor = {
                      default_policy = "deny";
                      rules = [ { subject = "group:tandoor-users"; } ];
                    };
                    vaultwarden = {
                      default_policy = "deny";
                      rules = [ { subject = "group:vaultwarden-users"; } ];
                    };
                  };
                  cors = {
                    endpoints = [ "token" ];
                    allowed_origins = [ "https://${subdomains.opencloud}.${domain}" ];
                  };
                  clients = [
                    {
                      client_id = "JuhCQHaHI65vm~.Oyw7F~X9nFiJpC1UsyxMzthVhDHwzjfcJhofhxV43Ezcs31Er";
                      client_name = "Immich";
                      client_secret = getClientSecret "immich";
                      redirect_uris = [
                        "https://${subdomains.immich}.${domain}/auth/login"
                        "https://${subdomains.immich}.${domain}/user-settings"
                        "app.immich:///oauth-callback"
                      ];
                      scopes = [
                        "openid"
                        "email"
                        "profile"
                      ];
                      token_endpoint_auth_method = "client_secret_post";
                      pre_configured_consent_duration = "1 month";
                    }
                    {
                      client_id = "7Fmtx-TlskeuagWedosmtKublan0JgxbMRe5V.SZyWR-GeNcOc1ngXoXpZ8U5SeI";
                      client_name = "Jellyfin";
                      client_secret = getClientSecret "jellyfin";
                      redirect_uris = [
                        "https://${subdomains.jellyfin}.${domain}/sso/OID/redirect/authelia"
                        "org.jellyfin.mobile://login-callback"
                      ];
                      scopes = [
                        "openid"
                        "profile"
                        "groups"
                      ];
                      token_endpoint_auth_method = "client_secret_post";
                      pre_configured_consent_duration = "1 month";
                    }
                    {
                      client_id = "ze1RwDxg_zLBH40.D9eP3RPbXl.fa~c2Q99q8vbwIQVZqFcn37GtzP3Wbk-HhsBO";
                      client_name = "Tandoor Recipes";
                      client_secret = getClientSecret "tandoor";
                      redirect_uris = [
                        "https://${subdomains.tandoor}.${domain}/accounts/oidc/authelia/login/callback/"
                      ];
                      scopes = [
                        "openid"
                        "profile"
                        "email"
                      ];
                      authorization_policy = "tandoor";
                      token_endpoint_auth_method = "client_secret_post";
                      pre_configured_consent_duration = "1 month";
                    }
                    {
                      client_id = "9j4m5zcr5c51gJB6Qs50bChpQFWj3Htzc4wj3F2SMGVtIw-LhF3k8XpdXsWLP7YN";
                      client_name = "OpenCloud (Web)";
                      client_secret = "";
                      public = true;
                      redirect_uris = [
                        "https://${subdomains.opencloud}.${domain}/"
                        "https://${subdomains.opencloud}.${domain}/oidc-callback.html"
                        "https://${subdomains.opencloud}.${domain}/oidc-silent-redirect.html"
                      ];
                      scopes = [
                        "openid"
                        "profile"
                        "email"
                        "groups"
                      ];
                      pre_configured_consent_duration = "1 month";
                    }
                    {
                      client_id = "OpenCloudDesktop";
                      client_name = "OpenCloud (Desktop)";
                      client_secret = "";
                      public = true;
                      redirect_uris = [
                        "http://127.0.0.1"
                        "http://localhost"
                      ];
                      scopes = [
                        "openid"
                        "profile"
                        "email"
                        "groups"
                        "offline_access"
                      ];
                      response_types = [ "code" ];
                      grant_types = [
                        "refresh_token"
                        "authorization_code"
                      ];
                      pre_configured_consent_duration = "1 month";
                    }
                    {
                      client_id = "OpenCloudAndroid";
                      client_name = "OpenCloud (Android)";
                      client_secret = "";
                      public = true;
                      redirect_uris = [ "oc://android.opencloud.eu" ];
                      scopes = [
                        "openid"
                        "profile"
                        "email"
                        "groups"
                        "offline_access"
                      ];
                      response_types = [ "code" ];
                      grant_types = [
                        "refresh_token"
                        "authorization_code"
                      ];
                      pre_configured_consent_duration = "1 month";
                    }
                    {
                      client_id = "OpenCloudIOS";
                      client_name = "OpenCloud (iOS)";
                      client_secret = "";
                      public = true;
                      redirect_uris = [ "oc://ios.opencloud.eu" ];
                      scopes = [
                        "openid"
                        "profile"
                        "email"
                        "groups"
                        "offline_access"
                      ];
                      response_types = [ "code" ];
                      grant_types = [
                        "refresh_token"
                        "authorization_code"
                      ];
                      pre_configured_consent_duration = "1 month";
                    }
                    {
                      client_id = "j-rWSHQpg-BvMn8f2y3NB367j2POzf9BBtwZCUVLgRKRmNHHqagmgVba11L2hyAPQwpcomzG";
                      client_name = "Vaultwarden";
                      client_secret = getClientSecret "vaultwarden";
                      redirect_uris = [ "https://${subdomains.vaultwarden}.${domain}/identity/connect/oidc-signin" ];
                      scopes = [
                        "openid"
                        "email"
                        "profile"
                        "offline_access"
                      ];
                      authorization_policy = "vaultwarden";
                      response_types = [ "code" ];
                      grant_types = [
                        "refresh_token"
                        "authorization_code"
                      ];
                      pre_configured_consent_duration = "1 month";
                    }
                    {
                      client_id = "VPSq_HeaAKSxNyC87AojNrNP11G4z-4uC-P_Tf4iTYL.cHfQSQ6-LRwg4mTAWodyZeRzwAaJ";
                      client_name = "qui";
                      client_secret = getClientSecret "qui";
                      redirect_uris = [ "https://${subdomains.qui}.${domain}/api/auth/oidc/callback" ];
                      scopes = [
                        "openid"
                        "profile"
                        "email"
                      ];
                      authorization_policy = "qui";
                      token_endpoint_auth_method = "client_secret_post";
                      pre_configured_consent_duration = "1 month";
                    }
                    {
                      client_id = "AVPqAoRkZefEH0~Z_-5lR~Tbrcn7MymBdh0JK1H81K5XIToM28y3t8qCopT0p4tA2lUImqfK";
                      client_name = "BookOrbit";
                      client_secret = getClientSecret "bookorbit";
                      redirect_uris = [
                        "https://${subdomains.bookorbit}.${domain}/oauth2-callback"
                        "bookorbit://oauth2-callback"
                      ];
                      scopes = [
                        "openid"
                        "profile"
                        "email"
                      ];
                      token_endpoint_auth_method = "client_secret_post";
                      pre_configured_consent_duration = "1 month";
                    }
                  ];
                };
              };
              environmentVariables = {
                AUTHELIA_AUTHENTICATION_BACKEND_LDAP_PASSWORD_FILE = "%d/ldap-pass";
                AUTHELIA_NOTIFIER_SMTP_PASSWORD_FILE = "%d/smtp";
                AUTHELIA_STORAGE_POSTGRES_PASSWORD_FILE = "%d/pg-pass";
                X_AUTHELIA_CONFIG_FILTERS = "template";
              };
            };
            systemd.services.authelia-main.serviceConfig = {
              # To allow access to Redis's unix socket.
              SupplementaryGroups = config.services.redis.servers.authelia.group;
              LoadCredential = [
                "ldap-pass:ldap-pass"
                "pg-pass:pg-pass"
                "smtp:smtp"
              ]
              ++ map (name: "client-${name}:client-${name}") (builtins.attrNames clientSecrets);
            };

            services.crowdsec = lib.mkIf globalConfig.modules.crowdsec-lapi.enable {
              enable = true;
              autoUpdateService = true;
              name = "${globalConfig.networking.hostName}-authelia";

              hub.collections = [
                "crowdsecurity/linux"
                "LePresidente/authelia"
              ];

              settings = {
                acquisitions = [
                  {
                    source = "journalctl";
                    journalctl_filter = [ "_SYSTEMD_UNIT=authelia-main.service" ];
                    labels.type = "syslog";
                    use_time_machine = true;
                  }
                ];
                config.api.client.credentials_path = "\${CREDENTIALS_DIRECTORY}/csec-creds";
              };
            };
            systemd.services.crowdsec-setup.serviceConfig.LoadCredential = [ "csec-creds:csec-creds" ];
            systemd.services.crowdsec.serviceConfig.LoadCredential = [ "csec-creds:csec-creds" ];

            # Local Redis container over a unix socket for simplicity.
            services.redis.servers.authelia.enable = true;

            system.stateVersion = "25.05";
          };
      };
    };
}
