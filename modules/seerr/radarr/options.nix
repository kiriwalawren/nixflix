{ config, lib, ... }:
with lib;
let
  secrets = import ../../../lib/secrets { inherit lib; };

  radarrServerModule = types.submodule {
    options = {
      hostname = mkOption {
        type = types.str;
        default = "127.0.0.1";
        description = "Radarr hostname";
      };

      port = mkOption {
        type = types.port;
        default = 7878;
        description = "Radarr port";
      };

      apiKey = secrets.mkSecretOption { description = "Radarr API key."; };

      useSsl = mkOption {
        type = types.bool;
        default = false;
        description = "Use SSL to connect to Radarr";
      };

      baseUrl = mkOption {
        type = types.str;
        default = "";
        example = "/radarr";
        description = "Radarr URL base";
      };

      activeProfileName = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Quality profile name. Defaults to the first profile without `anime` in its name, preferring those Recyclarr manages, or the first profile if all of them have it.";
      };

      activeDirectory = mkOption {
        type = types.str;
        default = head (config.nixflix.radarr.mediaDirs or [ "/movies" ]);
        defaultText = literalExpression ''head (config.nixflix.radarr.mediaDirs or ["/movies"])'';
        description = "Root folder for movies";
      };

      is4k = mkOption {
        type = types.bool;
        default = false;
        description = "Is this a 4K Radarr instance";
      };

      minimumAvailability = mkOption {
        type = types.enum [
          "announced"
          "inCinemas"
          "released"
        ];
        default = "released";
        description = "Minimum availability for movies";
      };

      isDefault = mkOption {
        type = types.bool;
        default = false;
        description = "Is this the default Radarr instance";
      };

      externalUrl = mkOption {
        type = types.str;
        default = "";
        description = "External URL for Radarr";
      };

      syncEnabled = mkOption {
        type = types.bool;
        default = false;
        description = "Enable automatic sync with Radarr";
      };

      preventSearch = mkOption {
        type = types.bool;
        default = false;
        description = "Prevent Seerr from triggering searches";
      };
    };
  };

  defaultInstance =
    (optionalAttrs (config.nixflix.radarr.enable or false) {
      Radarr = {
        hostname = config.nixflix.radarr.connectionAddress;
        port = config.nixflix.radarr.config.hostConfig.port or 7878;
        inherit (config.nixflix.radarr.config) apiKey;
        baseUrl = config.nixflix.radarr.config.hostConfig.urlBase;
        activeDirectory = head (config.nixflix.radarr.mediaDirs or [ "/data/media/movies" ]);
        isDefault = true;
        externalUrl =
          if config.nixflix.reverseProxy.enable then
            "${config.nixflix.reverseProxy.httpScheme}://${config.nixflix.radarr.subdomain}.${config.nixflix.reverseProxy.domain}${config.nixflix.radarr.config.hostConfig.urlBase}"
          else
            "";
      };
    })
    // (optionalAttrs (config.nixflix.radarr-anime.enable or false) {
      "Radarr Anime" = {
        hostname = config.nixflix.radarr-anime.connectionAddress;
        port = config.nixflix.radarr-anime.config.hostConfig.port or 7879;
        inherit (config.nixflix.radarr-anime.config) apiKey;
        baseUrl = config.nixflix.radarr-anime.config.hostConfig.urlBase;
        activeDirectory = head (config.nixflix.radarr-anime.mediaDirs or [ "/data/media/movies-anime" ]);
        isDefault = false;
        externalUrl =
          if config.nixflix.reverseProxy.enable then
            "${config.nixflix.reverseProxy.httpScheme}://${config.nixflix.radarr-anime.subdomain}.${config.nixflix.reverseProxy.domain}${config.nixflix.radarr-anime.config.hostConfig.urlBase}"
          else
            "";
      };
    });
in
{
  options.nixflix.seerr.radarr = mkOption {
    type = types.attrsOf radarrServerModule;
    default = defaultInstance;
    description = ''
      Radarr instances to configure. Automatically configured from `config.nixflix.radarr` and `config.nixflix.radarr-anime` when enabled, otherwise `{}`.

      Default instances can be overridden with `lib.mkForce {}`.

      Radarr servers in Seerr that are not declared here are deleted, also when this is empty.
    '';
    example = {
      Radarr = {
        apiKey._secret = "/run/secrets/radarr-apikey";
        activeProfileName = "HD-1080p";
        activeDirectory = "/movies";
      };
      "Radarr 4K" = {
        apiKey._secret = "/run/secrets/radarr-4k-apikey";
        activeProfileName = "UHD-2160p";
        activeDirectory = "/movies-4k";
        is4k = true;
      };
      "Radarr Anime" = {
        apiKey._secret = "/run/secrets/radarr-anime-apikey";
        activeDirectory = "/movies-anime";
      };
    };
  };
}
