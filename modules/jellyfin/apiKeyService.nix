{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../lib/readyTargets.nix { app = "jellyfin"; };
  secrets = import ../../lib/secrets { inherit lib; };
  inherit (config) nixflix;
  cfg = config.nixflix.jellyfin;

  db = "${cfg.dataDir}/data/jellyfin.db";

  keyFunctions = apiKey: ''
    API_KEY=${apiKey}

    # Validate format: prevent SQL injection
    if ! [[ "$API_KEY" =~ ^[A-Za-z0-9_-]+$ ]]; then
      echo "Invalid API key format: must only contain alphanumeric characters, underscores, or hyphens" >&2
      exit 1
    fi

    stored_key() {
      ${pkgs.sqlite}/bin/sqlite3 '${db}' "SELECT AccessToken FROM ApiKeys WHERE Name='nixflix'" 2>/dev/null || true
    }
  '';
in
{
  config = mkIf (nixflix.enable && cfg.enable) {
    # Jellyfin must be stopped to write its database
    systemd.services.jellyfin.serviceConfig = {
      LoadCredential = optional (secrets.isSecretRef cfg.apiKey) "apiKey:${toString cfg.apiKey._secret}";
      ExecStartPre = [
        (pkgs.writeShellScript "jellyfin-inject-api-key" ''
          set -eu

          # Jellyfin creates its database on its first start, and jellyfin-api-key restarts it then
          if [ ! -f '${db}' ]; then
            exit 0
          fi

          ${keyFunctions (
            if secrets.isSecretRef cfg.apiKey then
              ''"$(${pkgs.coreutils}/bin/cat "$CREDENTIALS_DIRECTORY/apiKey")"''
            else
              secrets.toShellValue cfg.apiKey
          )}

          if [ "$(stored_key)" = "$API_KEY" ]; then
            exit 0
          fi

          ${pkgs.sqlite}/bin/sqlite3 -bail '${db}' <<SQL
          BEGIN TRANSACTION; DELETE FROM ApiKeys WHERE Name='nixflix'; INSERT INTO ApiKeys (AccessToken, Name, DateCreated, DateLastActivity) VALUES ('$API_KEY', 'nixflix', datetime('now'), datetime('now')); COMMIT;
          SQL

          echo "API key injected successfully"
        '')
      ];
    };

    systemd.services.jellyfin-api-key = ready.mkSetupService {
      description = "Inject Jellyfin API key into database";
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        Type = "oneshot";
        User = "root";
        SuccessExitStatus = "SIGTERM";
      };

      path = [ pkgs.systemd ];

      script = ''
        set -eu

        ${keyFunctions (secrets.toShellValue cfg.apiKey)}

        if [ "$(stored_key)" = "$API_KEY" ]; then
          echo "API key is already correct, no changes needed"
          exit 0
        fi

        echo "Restarting Jellyfin to inject its API key..."
        systemctl restart jellyfin.service
      '';
    };
  };
}
