{ lib, notifLib, ... }:
with lib;
with notifLib;
let
  aPIKey = cfg: {
    aPIKey = mkOption {
      type = types.anything;
      internal = true;
      default = cfg.apiKey;
      description = "Alias of apiKey under the field name this service uses.";
    };
  };
in
mkConnectorOption {
  implementationName = "Notifiarr";
  description = "Notifiarr notification definition for Starr services.";
  perService = {
    cleanuparr = {
      provider = "Notifiarr";
      mappedFields = [ "apiKey" ];
      fields.channelId = field types.str "Discord channel ID that Notifiarr posts Cleanuparr's notifications in.";
      toCleanuparr = r: {
        inherit (r) apiKey;
        channelId = r.channelId or null;
      };
      required = _: [
        "apiKey"
        "channelId"
      ];
    };
    sonarr = { };
    radarr.fields = aPIKey;
    lidarr.fields = aPIKey;
    prowlarr.fields = aPIKey;
  };
  fields = {
    apiKey = secretField "Your API key from your Notifiarr profile.";
  };
}
