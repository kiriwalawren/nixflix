{ config, lib, ... }:
with lib;
let
  secrets = import ../../lib/secrets { inherit lib; };

  categoriesOption = mkOption {
    type = types.submodule {
      options = {
        radarr = mkOption {
          type = types.str;
          default = "radarr";
          description = "The categories to use for the Radarr instance";
        };

        radarr-anime = mkOption {
          type = types.str;
          default = "radarr-anime";
          description = "The categories to use for the Radarr Anime instance";
        };

        sonarr = mkOption {
          type = types.str;
          default = "sonarr";
          description = "The categories to use for the Sonarr instance";
        };

        sonarr-anime = mkOption {
          type = types.str;
          default = "sonarr-anime";
          description = "The categories to use for the Sonarr Anime instance";
        };

        lidarr = mkOption {
          type = types.str;
          default = "lidarr";
          description = "The categories to use for the Lidarr instance";
        };

        prowlarr = mkOption {
          type = types.str;
          default = "prowlarr";
          description = "The categories to use for the Prowlarr instance";
        };
      };
    };

    default = { };
    description = "Categories per Starr service instance";
  };

  mkMappingOption =
    serviceName: newznabCategory:
    mkOption {
      type = types.listOf types.int;
      default = optional config.nixflix.${serviceName}.enable newznabCategory;
      defaultText = literalExpression "lib.optional config.nixflix.${serviceName}.enable ${toString newznabCategory}";
      example = [ newznabCategory ];
      description = ''
        Indexer categories that Prowlarr sends to `categories.${serviceName}` on this client.
        An empty list omits the mapping.
      '';
    };

  prowlarrCategoryMappingsOption = mkOption {
    type = types.submodule {
      options = {
        radarr = mkMappingOption "radarr" 2000;
        radarr-anime = mkMappingOption "radarr-anime" 2070;
        sonarr = mkMappingOption "sonarr" 5000;
        sonarr-anime = mkMappingOption "sonarr-anime" 5070;
        lidarr = mkMappingOption "lidarr" 3000;
      };
    };
    default = { };
    description = ''
      Prowlarr's "Mapped Categories" for this client. A release grabbed from Prowlarr's
      Search page goes to the client category of the service whose indexer categories match it,
      instead of `categories.prowlarr`. Replaces any mappings set in Prowlarr's UI.
    '';
  };

  mkDownloadClientType =
    {
      implementationName,
      enable ? { },
      dependencies ? { },
      host ? { },
      port ? { },
      urlBase ? { },
      extraOptions ? { },
    }:
    types.submodule {
      freeformType = types.attrsOf types.anything;
      options = {
        enable = mkOption (
          {
            type = types.bool;
            default = false;
            description = "Whether or not this download client is enabled.";
          }
          // enable
        );

        dependencies = mkOption (
          {
            type = types.listOf types.str;
            default = [ ];
            description = "systemd services that this integration depends on";
          }
          // dependencies
        );

        name = mkOption {
          type = types.str;
          default = implementationName;
          description = "User-defined name for the download client instance.";
        };

        implementationName = mkOption {
          type = types.str;
          readOnly = true;
          default = implementationName;
          description = "Type of download client to configure (matches schema implementationName).";
        };

        host = mkOption (
          {
            type = types.str;
            description = "Host of the download client.";
            default = "127.0.0.1";
            example = "example.com";
          }
          // host
        );

        port = mkOption (
          {
            type = types.port;
            description = "Port of the download client.";
            default = 8080;
          }
          // port
        );

        urlBase = mkOption (
          {
            type = types.str;
            description = "Adds a prefix to the ${implementationName} url, such as http://[host]:[port]/[urlBase].";
            default = "";
          }
          // urlBase
        );

        categories = categoriesOption;

        prowlarrCategoryMappings = prowlarrCategoryMappingsOption;
      }
      // extraOptions;
    };

  sabnzbdType = mkDownloadClientType {
    implementationName = "SABnzbd";

    enable = {
      default = config.nixflix.usenetClients.sabnzbd.enable;
      defaultText = literalExpression "config.nixflix.usenetClients.sabnzbd.enable";
    };

    dependencies.default = [ "sabnzbd-ready.target" ];

    host = {
      default = config.nixflix.usenetClients.sabnzbd.connectionAddress;
      defaultText = literalExpression "config.nixflix.usenetClients.sabnzbd.connectionAddress";
    };

    port = {
      default = config.nixflix.usenetClients.sabnzbd.settings.misc.port;
      defaultText = literalExpression "config.nixflix.usenetClients.sabnzbd.settings.misc.port";
      example = 8080;
    };

    urlBase = {
      default =
        if config.nixflix.usenetClients.sabnzbd.settings.misc.url_base == "" then
          ""
        else
          lib.removePrefix "/" config.nixflix.usenetClients.sabnzbd.settings.misc.url_base;
      defaultText = literalExpression ''
        if config.nixflix.usenetClients.sabnzbd.settings.misc.url_base == "" then
          ""
        else
          lib.removePrefix "/" config.nixflix.usenetClients.sabnzbd.settings.misc.url_base;
      '';
      example = "/sabnzbd";
    };

    extraOptions = {
      apiKey = secrets.mkSecretOption {
        description = "API key for the download client.";
        default = config.nixflix.usenetClients.sabnzbd.settings.misc.api_key;
        defaultText = literalExpression "config.nixflix.usenetClients.sabnzbd.settings.misc.api_key";
        nullable = true;
      };
    };
  };

  qbittorrentType = mkDownloadClientType {
    implementationName = "qBittorrent";

    enable = {
      default = config.nixflix.torrentClients.qbittorrent.enable;
      defaultText = literalExpression "config.nixflix.torrentClients.qbittorrent.enable";
    };

    dependencies.default = [ "qbittorrent-ready.target" ];

    host = {
      default = config.nixflix.torrentClients.qbittorrent.connectionAddress;
      defaultText = literalExpression "config.nixflix.torrentClients.qbittorrent.connectionAddress";
    };

    port = {
      default = config.services.qbittorrent.webuiPort;
      defaultText = literalExpression "config.services.qbittorrent.webuiPort";
      example = 8080;
    };

    urlBase = {
      example = "qbittorrent";
    };

    extraOptions = {
      username = secrets.mkSecretOption {
        nullable = true;
        description = "Username key for the download client.";
        default = config.services.qbittorrent.serverConfig.Preferences.WebUI.Username or null;
        defaultText = literalExpression "config.services.qbittorrent.serverConfig.Preferences.WebUI.Username";
      };

      password = secrets.mkSecretOption {
        nullable = true;
        description = "Password for the download client.";
        default = config.nixflix.torrentClients.qbittorrent.password or null;
        defaultText = literalExpression "config.nixflix.torrentClients.qbittorrent.password";
      };
    };
  };

  rtorrentType = mkDownloadClientType {
    implementationName = "rTorrent";

    port = {
      description = "Port of the download client. Note: SABnzbd also defaults to port 8080, so set distinct ports when both are enabled.";
    };

    urlBase = {
      description = ''
        Path to the XMLRPC endpoint, see http(s)://[host]:[port]/[urlPath].
        This is usually RPC2 or [path to ruTorrent]/plugins/rpc/rpc.php when using ruTorrent.
      '';
      default = "RPC2";
      example = "rtorrent/RPC2";
    };

    extraOptions = {
      username = secrets.mkSecretOption { description = "Username key for the download client."; };

      password = secrets.mkSecretOption { description = "Password for the download client."; };
    };
  };

  transmissionType = mkDownloadClientType {
    implementationName = "Transmission";

    port.default = 9091;

    urlBase = {
      description = ''
        Adds a prefix to the Transmission rpc url, eg http://[host]:[port]/[urlBase]/rpc
      '';
      default = "/transmission/";
    };

    extraOptions = {
      username = secrets.mkSecretOption { description = "Username key for the download client."; };

      password = secrets.mkSecretOption { description = "Password for the download client."; };
    };
  };

  delugeType = mkDownloadClientType {
    implementationName = "Deluge";

    port.default = 8112;

    urlBase = {
      description = ''
        Adds a prefix to the deluge json url, see http://[host]:[port]/[urlBase]/json
      '';
      default = "";
      example = "deluge";
    };

    extraOptions = {
      password = secrets.mkSecretOption { description = "Password for the download client."; };
    };
  };
in
{
  options.nixflix.downloadarr = mkOption {
    type = types.submodule {
      options = {
        enable = mkOption {
          type = types.bool;
          default = true;
          description = "Whether to enable Downloadarr. When it is disabled, download clients in the Starr services are left alone.";
        };
        sabnzbd = mkOption {
          type = sabnzbdType;
          default = { };
          description = "SABnzbd download client definition for Starr services.";
        };

        qbittorrent = mkOption {
          type = qbittorrentType;
          default = { };
          description = "qBittorrent download client definition for Starr services.";
        };

        rtorrent = mkOption {
          type = rtorrentType;
          default = { };
          description = "rTorrent download client definition for Starr services.";
        };

        deluge = mkOption {
          type = delugeType;
          default = { };
          description = "Deluge download client definition for Starr services.";
        };

        transmission = mkOption {
          type = transmissionType;
          default = { };
          description = "Transmission download client definition for Starr services.";
        };

        extraClients = mkOption {
          type = types.listOf (types.attrsOf types.anything);
          default = [ ];
          description = ''
            For more clients or if you have more than one instance of a specific client.
            Follows the same schema general schema as the other options. `implementationName` is a required field.

            A list of implementation names can be acquired with:

            ```sh
            sudo curl -s --variable key@</path/to/prowlarr/api_key> --expand-header "X-Api-Key: {{key:trim}}" "http://127.0.0.1:9696/api/v1/downloadclient/schema" | jq '.[].implementationName'
            ```

            You can run the following command to get the field names for a particular `implementationName`:

            ```sh
            sudo curl -s --variable key@</path/to/prowlarr/apiKey> --expand-header "X-Api-Key: {{key:trim}}" "http://127.0.0.1:9696/api/v1/downloadclient/schema" | jq '.[] | select(.implementationName=="<clientName>") | .fields'
            ```
          '';
        };
      };
    };
    default = { };
    description = ''
      Downloadarr is a service that is responsible for configuring Starr services with download clients.
      When you enable the service for that client to run, Downloadarr integrates it automatically with each Starr service.

      The list is small right now. However, Downloadarr itself supports supports more integrations than Nixflix supports.
      It just has less magic built in.

      Download clients that are not enabled here are deleted from the Starr services, also when none are enabled.

      Each module is currently only a subset of the options available. You can add more options reqresented
      in the UI if you know their keys.
    '';
  };
}
