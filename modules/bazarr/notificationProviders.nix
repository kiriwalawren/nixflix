{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  secrets = import ../../lib/secrets { inherit lib; };
  cfg = config.nixflix.bazarr;
  ready = import ../../lib/readyTargets.nix { app = "bazarr"; };
  mkSecureCurl = import ../../lib/mk-secure-curl.nix { inherit lib pkgs; };
  providerNames = import ./notificationProviderNames.nix;
  providers = cfg.notifications.providers;
  toApi = mapAttrs (_: provider: {
    enabled = provider.enable;
    inherit (provider) url;
  }) providers;

  declared = secrets.mkNestedJqSecretArgs toApi;

  # Bazarr only changes the providers it is sent, so every provider is sent:
  # the declared ones as declared, and the others disabled without a URL.
  # The result is a form body with one notifications-providers field each.
  toBody = ''
    ($template${concatMapStrings (assignment: " | ${assignment}") declared.assignments}) as $declared
    | $names
    | map(
        { name: ., enabled: false, url: null } + ($declared[.] // {})
        | "notifications-providers=\(tojson | @uri)"
      )
    | join("&")
  '';

  enabledNames = attrNames (filterAttrs (_: provider: provider.enable) providers);
in
{
  options.nixflix.bazarr.notifications.providers = mkOption {
    type = types.attrsOf (
      types.submodule {
        options = {
          enable = mkOption {
            type = types.bool;
            default = true;
            description = "Whether Bazarr sends notifications to this provider.";
          };
          url = secrets.mkSecretOption {
            example = "discord://webhook_id/webhook_token";
            description = ''
              The [Apprise URL](https://github.com/caronc/apprise/wiki) that
              Bazarr sends notifications to, such as
              `discord://webhook_id/webhook_token`.

              The URL decides which service is used, not the provider's name.
              The URLs of `Form`, `JSON` and `XML` can also use placeholders,
              such as `{bazarr_series_title}`, which Bazarr fills in for each
              notification.
            '';
          };
        };
      }
    );
    default = { };
    example = literalExpression ''
      {
        Discord.url = { _secret = "/run/secrets/bazarr-discord-url"; };
        Telegram = {
          enable = false;
          url = { _secret = "/run/secrets/bazarr-telegram-url"; };
        };
      }
    '';
    description = ''
      The notification providers in Bazarr's Settings → Notifications, by
      name.

      Each name is an Apprise service, as shown in Bazarr's web UI shows it, i.e.
      `"Discord"`, `"Pushover"` or `"Kodi/XBMC"`. The full list is in
      `modules/bazarr/notificationProviderNames.nix`.

      Providers that are not declared are disabled and their URL is removed.
    '';
  };

  config = mkIf (config.nixflix.enable && cfg.enable) {
    assertions = map (name: {
      assertion = elem name providerNames;
      message = "nixflix.bazarr.notifications.providers has an unknown provider: \"${name}\". The valid providers are in modules/bazarr/notificationProviderNames.nix.";
    }) (attrNames cfg.notifications.providers);

    systemd.services.bazarr-notification-providers = ready.mkSettingsService {
      description = "Configure Bazarr's notification providers";

      script = ''
        set -euo pipefail
        echo ${escapeShellArg "Enabling notification providers: ${if enabledNames == [ ] then "none" else concatStringsSep ", " enabledNames}"}

        body=$(${getExe pkgs.jq} --null-input --join-output \
          ${declared.flagsString} \
          --argjson names ${escapeShellArg (toJSON providerNames)} \
          --argjson template ${escapeShellArg (toJSON (secrets.stripSecretRefs toApi))} \
          ${escapeShellArg toBody})

        # sent on its own, because Bazarr writes providers to its database
        # before it validates any settings-* fields in the same request
        printf '%s' "$body" | ${
          mkSecureCurl cfg.settings.auth.apikey {
            url = "http://${cfg.connectionAddress}:${toString cfg.settings.general.port}${
              removeSuffix "/" (cfg.settings.general.base_url or "")
            }/api/system/settings";
            method = "POST";
            data = "@-";
            extraArgs = "-Sf --max-time 30";
          }
        }
      '';
    };
  };
}
