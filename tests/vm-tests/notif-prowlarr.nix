{
  system ? builtins.currentSystem,
  pkgs ? import <nixpkgs> { inherit system; },
  nixosModules,
}:
let
  prowlarrKey = "prowlarr0123456789abcdef01234567";
  webhookPort = 8099;
in
pkgs.testers.runNixOSTest {
  name = "notif-prowlarr";

  nodes.machine = {
    imports = [ nixosModules ];

    virtualisation = {
      cores = 2;
      memorySize = 2048;
    };

    # Prowlarr tests a connection before it saves it, so the webhook needs something that answers.
    services.nginx = {
      enable = true;
      virtualHosts.webhook = {
        listen = [
          {
            addr = "127.0.0.1";
            port = webhookPort;
          }
        ];
        locations."/".return = "200";
      };
    };

    nixflix = {
      enable = true;

      prowlarr = {
        enable = true;
        config = {
          apiKey._secret = pkgs.writeText "prowlarr-apikey" prowlarrKey;
          hostConfig = {
            username = "admin";
            password._secret = pkgs.writeText "prowlarr-password" "testpassword";
          };
        };
      };

      notif.webhook = {
        url = "http://127.0.0.1:${toString webhookPort}/hook";
        password._secret = pkgs.writeText "webhook-password" "webhook-secret";
        prowlarr = {
          enable = true;
          onHealthIssue = true;
          includeHealthWarnings = true;
          includeManualGrabs = true;
        };
      };
    };
  };

  testScript = ''
    import json

    start_all()

    KEY = "${prowlarrKey}"
    API = "http://127.0.0.1:9696/api/v1"

    machine.wait_for_unit("nginx.service")
    machine.wait_for_unit("prowlarr-notifications.service", timeout=300)

    def api(path, *args):
        return machine.succeed(f"curl -sf -H 'X-Api-Key: {KEY}' {' '.join(args)} {API}/{path}")

    def notifications():
        return json.loads(api("notification"))

    with subtest("the declared webhook is created with Prowlarr's triggers"):
        notifs = notifications()
        assert len(notifs) == 1, f"Expected 1 notification on Prowlarr, found {notifs}"
        hook = notifs[0]
        assert hook["implementationName"] == "Webhook", hook
        url = next(f["value"] for f in hook["fields"] if f["name"] == "url")
        assert url == "http://127.0.0.1:${toString webhookPort}/hook", url
        # onGrab and onApplicationUpdate are on in Prowlarr's UI by default, the health triggers off
        assert hook["onGrab"] is True, hook
        assert hook["onApplicationUpdate"] is True, hook
        assert hook["onHealthIssue"] is True, hook
        assert hook["onHealthRestored"] is False, hook
        assert hook["includeHealthWarnings"] is True, hook
        assert hook["includeManualGrabs"] is True, hook

    with subtest("a notification added in Prowlarr is deleted"):
        schema = next(
            s for s in json.loads(api("notification/schema"))
            if s["implementationName"] == "Webhook"
        )
        schema["name"] = "by hand"
        for field in schema["fields"]:
            if field["name"] == "url":
                field["value"] = "http://127.0.0.1:${toString webhookPort}/by-hand"
        machine.succeed(f"cat > /tmp/by-hand.json <<'EOF'\n{json.dumps(schema)}\nEOF")
        machine.succeed(
            f"curl -sf -X POST -H 'X-Api-Key: {KEY}' -H 'Content-Type: application/json' "
            f"-d @/tmp/by-hand.json '{API}/notification?forceSave=true'"
        )
        assert len(notifications()) == 2

        machine.succeed("systemctl restart prowlarr-notifications.service")
        names = [n["name"] for n in notifications()]
        assert names == ["Webhook"], f"Expected only the declared webhook, found {names}"
  '';
}
