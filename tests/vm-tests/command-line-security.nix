{
  system ? builtins.currentSystem,
  pkgs ? import <nixpkgs> { inherit system; },
  nixosModules,
}:
let
  # Every secret contains the marker, so it can be found in any recorded command
  marker = "argvleak";
  secret = name: { _secret = pkgs.writeText "secret-${name}" "${marker}${name}0000000000000000"; };
  secretPath = name: path: { _secret = pkgs.writeText "secret-${name}" path; };

  fixtures = "/var/lib/livetv-fixture";
  tunerPath = "${fixtures}/${marker}TunerUrl.m3u";
  guidePath = "${fixtures}/${marker}GuidePath.xml";

  admin = password: {
    password = secret password;
    policy.isAdministrator = true;
  };

  mkArr = name: port: mediaDir: {
    enable = true;
    mediaDirs = [ mediaDir ];
    config = {
      apiKey = secret "${name}Key";
      hostConfig = {
        inherit port;
        username = "admin";
        password = secret "${name}Password";
      };
    };
  };
in
(import pkgs.path {
  inherit system;
  config.allowUnfree = true;
}).testers.runNixOSTest
  {
    name = "command-line-security-test";

    nodes.machine = {
      imports = [ nixosModules ];

      virtualisation = {
        cores = 4;
        memorySize = 6 * 1024;
        diskSize = 6 * 1024;
      };

      security.audit = {
        enable = true;
        backlogLimit = 65536;
        rules = [ "-a always,exit -F arch=b64 -S execve -S execveat -k exec" ];
      };
      security.auditd = {
        enable = true;
        settings = {
          max_log_file = 2048;
          max_log_file_action = "ignore";
        };
      };

      systemd.services.livetv-fixture = {
        before = [ "jellyfin-livetv.service" ];
        requiredBy = [ "jellyfin-livetv.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          mkdir -p ${fixtures}
          printf '%s\n' '#EXTM3U' '#EXTINF:-1 tvg-id="news.test",Test News' 'http://127.0.0.1:9/news.m3u8' > ${tunerPath}
          printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?><tv><channel id="news.test"><display-name>Test News</display-name></channel></tv>' > ${guidePath}
        '';
      };

      nixflix = {
        enable = true;

        jellyfin = {
          enable = true;
          apiKey = secret "JellyfinKey";
          users = {
            admin = admin "JellyfinAdmin";
            viewer.password = secret "JellyfinViewer";
          };
          liveTv = {
            tuners.news.url = secretPath "tuner-url" tunerPath;
            listingProviders.guide.path = secretPath "guide-path" guidePath;
          };
        };

        seerr = {
          enable = true;
          apiKey = secret "SeerrKey";
          settings.users.syncJellyfinAdmins = true;
          settings.network.proxy = {
            user = secret "ProxyUser";
            password = secret "ProxyPassword";
          };
        };

        notif.discord = {
          webHookUrl = secretPath "discord-url" "https://discord.example/api/webhooks/1/${marker}DiscordUrl";
          seerr.enable = true;
        };

        maintainerr.enable = true;

        radarr = mkArr "Radarr" 7878 "/media/movies";
        sonarr = mkArr "Sonarr" 8989 "/media/tv";
        lidarr = mkArr "Lidarr" 8686 "/media/music";

        bazarr = {
          enable = true;
          application.general = {
            security = {
              apiKey = secret "BazarrKey";
              authentication.form = {
                username = secret "BazarrUser";
                password = secret "BazarrPassword";
              };
            };
            webhooks = {
              url = secretPath "bazarr-webhook-url" "http://127.0.0.1:9/${marker}BazarrWebhookUrl";
              username = secret "BazarrWebhookUser";
              password = secret "BazarrWebhookPassword";
            };
          };
          notifications.providers.Discord.url = secretPath "bazarr-discord-url" "discord://1/${marker}BazarrDiscordUrl";
          providers.subtitles.providers.opensubtitlescom = {
            enable = true;
            username = secret "OpensubtitlesUser";
            password = secret "OpensubtitlesPassword";
          };
        };

        prowlarr = {
          enable = true;
          config = {
            apiKey = secret "ProwlarrKey";
            hostConfig = {
              username = "admin";
              password = secret "ProwlarrPassword";
            };
          };
        };

        torrentClients.qbittorrent = {
          enable = true;
          password = secret "Qbittorrent";
          serverConfig = {
            LegalNotice.Accepted = true;
            Preferences.WebUI.LocalHostAuth = false;
          };
        };

        usenetClients.sabnzbd = {
          enable = true;
          settings.misc = {
            api_key = secret "SabnzbdKey";
            nzb_key = secret "SabnzbdNzbKey";
          };
        };

        slskd = {
          enable = true;
          vpn.enable = false;
          username = secret "SlskdUser";
          password = secret "SlskdPassword";
          apiKey = secret "SlskdKey";
          settings.soulseek = {
            username = secret "SoulseekUser";
            password = secret "SoulseekPassword";
          };
        };

        navidrome = {
          enable = true;
          libraries.Extra.path = "/data/media/extra";
          users = {
            admin = {
              userName = "admin";
              isAdmin = true;
              password = secret "NavidromeAdmin";
            };
            listener = {
              userName = "listener";
              password = secret "NavidromeListener";
            };
          };
          plugins.audiomuseai = {
            enable = true;
            config = {
              apiUrl = "http://audiomuseai.example.com:8000";
              apiToken = secret "NavidromePlugin";
            };
          };
        };

        aurral = {
          enable = true;
          apiKey = secret "AurralKey";
          settings.users = {
            admin = {
              username = "admin";
              role = "admin";
              password = secret "AurralAdmin";
            };
            listener.password = secret "AurralListener";
          };
        };
      };
    };

    testScript = ''
      import re
      from collections import defaultdict

      MARKER = "${marker}"

      def recorded_commands():
          machine.succeed("auditctl -s | grep -qx 'lost 0'")
          machine.copy_from_machine("/var/log/audit/audit.log", "")
          records = defaultdict(dict)
          with open(machine.out_dir / "audit.log", encoding="utf-8", errors="replace") as log:
              for line in log:
                  if not line.startswith("type=EXECVE"):
                      continue
                  event = line.split("audit(", 1)[1].split(")", 1)[0]
                  # An argument is quoted, or hex-encoded if it has special characters. Long ones come in chunks.
                  for arg, value in re.findall(r' a(\d+)(?:\[\d+\])?=("[^"]*"|[0-9A-F]+|\(null\))', line):
                      text = value[1:-1] if value.startswith('"') else (
                          "" if value == "(null)" else bytes.fromhex(value).decode("utf-8", "replace")
                      )
                      args = records[event]
                      args[int(arg)] = args.get(int(arg), "") + text
          return [[args[i] for i in sorted(args)] for args in records.values()]

      start_all()
      machine.wait_for_unit("multi-user.target", timeout=1500)
      print(machine.succeed("systemctl --failed --no-legend"))
      machine.succeed("test -z \"$(systemctl --failed --no-legend)\"")

      # A secret passed on purpose must be found, both plain and hex-encoded
      machine.succeed(f"/run/current-system/sw/bin/true {MARKER}Plain '\"{MARKER}Quoted\" x'")

      commands = recorded_commands()
      print(f"Recorded {len(commands)} commands")

      leaks = defaultdict(set)
      for command in commands:
          for name in re.findall(MARKER + r"([A-Za-z]+)", " ".join(command)):
              leaks[name].add(command[0].rsplit("/", 1)[-1])

      assert leaks.pop("Plain", None) and leaks.pop("Quoted", None), "The deliberate leak was not found"

      for name, programs in sorted(leaks.items()):
          print(f"LEAK: {name} in the arguments of {', '.join(sorted(programs))}")
      assert not leaks, f"Secrets in command arguments: {', '.join(sorted(leaks))}"
    '';
  }
