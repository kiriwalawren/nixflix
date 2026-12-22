{ lib, ... }: with lib;
{
  options.nixflix.seerr.settings.overrideRules = mkOption {
    type = types.listOf (
      types.submodule {
        options = {
          service = mkOption {
            type = types.str;
            example = "Radarr";
            description = "Name of the Radarr or Sonarr server in `nixflix.seerr.radarr` or `nixflix.seerr.sonarr` that the rule belongs to.";
          };

          keywords = mkOption {
            type = types.listOf types.ints.positive;
            default = [ ];
            example = [ 210024 ];
            description = "TMDB keyword IDs. The rule applies to media that have at least one of them. `210024` is TMDB's `anime` keyword.";
          };

          genres = mkOption {
            type = types.listOf types.ints.positive;
            default = [ ];
            example = [ 16 ];
            description = "TMDB genre IDs. The rule applies to media that have at least one of them.";
          };

          languages = mkOption {
            type = types.listOf types.str;
            default = [ ];
            example = [ "ja" ];
            description = "Original languages as ISO 639-1 codes. The rule applies to media in one of them.";
          };

          qualityProfile = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = "[Anime] Remux-1080p";
            description = "Name of the quality profile in Radarr or Sonarr. It may be one that Recyclarr creates.";
          };

          rootFolder = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Root folder in Radarr or Sonarr.";
          };

          tags = mkOption {
            type = types.listOf (types.strMatching "[a-z0-9-]+");
            default = [ ];
            description = "Tags (by label) in Radarr or Sonarr, added to the tags of the server.";
          };
        };
      }
    );
    default = [ ];
    example = literalExpression ''
      [
        {
          service = "Radarr";
          keywords = [ 210024 ];
          qualityProfile = "[Anime] Remux-1080p";
          rootFolder = "''${config.nixflix.mediaDir}/movies-anime";
        }
      ]
    '';
    description = ''
      Override rules, which Seerr calls "Override Rules". A rule applies to a request sent to its `service` for
      media that match all of its conditions (`keywords`, `genres` and `languages`), and sets the quality profile,
      root folder and tags it declares instead of the server's. When several rules match, Seerr uses the one with
      the most conditions. Seerr applies a rule to anime series only when its `keywords` include `210024`, because
      the anime settings of the Sonarr server already cover them.

      A rule whose quality profile, root folder or tag does not exist in Radarr or Sonarr is skipped with a warning.

      Rules have no name in Seerr, so they are matched by all of their fields. Override rules in Seerr that are not
      declared are deleted, also when this is empty.
    '';
  };
}
