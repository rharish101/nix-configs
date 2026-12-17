# SPDX-FileCopyrightText: 2025 Harish Rajagopal <harish.rajagopals@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

let
  # SSH public key for remote access from personal desktop (artorias)
  artoriasKey = "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAvhX37UUqmV9uu1dqBGcOGWgj5ERBe7RZTrumKZtu0LoNTd9RPnXd+l+SX02mqpKUw9DjOFYNpi5sPpWo6cK9n6KBG/OWkl4jmTkLdxBxyvez2U4v/YbavP8uXn5tpEz5GnYsZF4ySkHGl/cfMqL5Fz/Y2E8HovAkDRtjkJjL4Po6d8Ubr7n+ioQfBKPhmXBDYabnV6KfLoKlWwUSlhv/QMM65DO4pHrzg5HOhCNED2KDQZLOLVez7RuaAgRCrymkXjkSG87x8FxnICXC2S3jCwwFSlRIxNmvaj7o4oxmLjyigbJ8fcDBeVY7XVvs6S7Ni2FnRruytLOHZksZ76AweQZ1OBhofAvCj7T7TQo8fCRgBc9hRRxhDxZIcYaBDoo60ieMpFSB42nMmq8y5zUJ69kwFk8TwQsotCpaJjihJ/GXlvvM2NZeJeJZUFD5BOCp4Sr5nQCYE7l2caMdnQ+YZsn6Re7d+iWUzM9VKvjITwth+L1nebxpSf/VI+ff7V+JbKnxtV4UHP+xrBQP1zyfCPcFwsKbp5KjWawuB3ZSDa3nq8WK6aVh5B6YTP9oNKGqnswWWS88EoBGbNPjjJ+vKntGdBBXHSVbB9eixPXC/MpgubK0uo8KWWqB4eUe5OtqWHKQlmPwNEUiDMc2uUq4hbDmv3peGv8EcBO/zHD66X0kk2n5ByTTcvfjc3UpgqkhC1njoDxDfOkw/OpLXJfRNvNZHmi1STUUXo3jZn4NqZ2X6PSL8CCOMjjUeJxcCiv7WA1VxohGQ/qRUREOcPpBCUNjUSbGlLC1/G21TAzyBwcxNUhNTPCWD+ef/VzP1DfgAAyDHgk19Oav0RrsnRY+aDNEaLU7qxCAwa6trXT7JySO/8/9x1X5HVZB6R7+IjtFESgG/5SNHnlXQufA3t1syIdDtAzHkp7xYGeEhSqjmjNFOf6apiI+S/UXCkzML8VqWy/n6KVELbNnK7DJo3m3E3g6N/91KQ8+xmHigz7hwKm2iCYFCHe1f3aWvIlqkXpfi9XFFDpg8zXjdebiuosU7UAxC84R/zuOl45kMoH4RChjevXFicUAcWsDgQl5mN0KkGCwy8voR5caLwWO6+7c/OieSKF5+UtnsramGMIziMtNyKpFRB19tyav8/mOtiHVRIlDAhk0Y3J/xbfwc43GNxgd6xyRzzL2E6QPfSdLine/8NGZPTgfW28FPFlm3tXk5ZI4AqQFBrhwFMXmJ2JZh9JqmF8p5mimZ9So+0jfLmP6A+904D74uIDMbNmLcB9mjBL5U8CzFImWzbSDj0o2HWtzm+gslWrp0FtfGyOvSnqEsSQnRlYBCZdVIcdcGAJ0r95BZOzOwuVaaOhoMn0ps+r9HEYBpp/7Erml9QEI7Bu51Ffutfr/f6EStPiaLr3okQuYM12XFoWH8qhaNw4c3uIpNfjgAK9tgDOKlhsrZDIoFrZ4lFEMwa3+Ot+F5AFjDy0DZJpBX3pD0Uimr3wcbwMVdtL/uad+Bm2IF7X0DIZdv+IiSa1EofMxBmk1XfVwiB4AnKQxpJ28eLBCskKGaRbIV525J+rkM9Y335xhfYuxyDdkUUgcjuupN1vdaUYoqYnASXBLM8lnR1wK5jJd4oliicdaaLIwDh+FxED+c3/GahPNEeYGQ9L5yCTL7fa0nYF5XJWDLA3gXgg7xmfHdCwB0i/w8FuP2oN+0QIexJet8Eflj++9GhxV+CadFdlA5qEBlWYm1a7h3u0tKx3nYgmmPvTGeS0VVR2pnDQTcRQcb5wXd0qNeTfgx1cJBXgJ artorias";
in
{ config, inputs, ... }:
{
  imports = [ inputs.sops-nix.nixosModules.sops ];

  sops.defaultSopsFile = ../../secrets/secrets.yaml;
  sops.age.keyFile = "${config.modules.impermanence.path}/var/lib/sops-nix/key.txt";

  sops.secrets."users/root".neededForUsers = true;
  sops.secrets."users/rharish".neededForUsers = true;

  users.users.root = {
    hashedPasswordFile = config.sops.secrets."users/root".path;
    openssh.authorizedKeys.keys = [ artoriasKey ];
  };
  users.users.rharish = {
    hashedPasswordFile = config.sops.secrets."users/rharish".path;
    openssh.authorizedKeys.keys = [ artoriasKey ];
  };
}
