# The subtitle providers in Bazarr's Settings → Providers. Their options are
# generated into gen/providers.nix by update.sh; this declares and forwards
# them.
{ config, lib, ... }:
with lib;
let
  cfg = config.nixflix.bazarr;
  # Each provider's Bazarr key, description, options, and the setting that each
  # option sets
  generated = import ./gen/providers.nix { inherit lib; };
  inherit (cfg.providers.subtitles) providers;
in
{
  options.nixflix.bazarr.providers.subtitles.providers = mkOption {
    type = types.submodule {
      options = mapAttrs (
        _: provider:
        mkOption {
          type = types.submodule {
            options = provider.options // {
              enable = mkEnableOption "the `${provider.key}` subtitle provider";
            };
          };
          default = { };
          inherit (provider) description;
        }
      ) generated;
    };
    default = { };
    description = "The subtitle providers that Bazarr searches.";
  };

  config = mkIf (config.nixflix.enable && cfg.enable) {
    nixflix.bazarr.settings = {
      general.enabled_providers = mkDefault (
        mapAttrsToList (_name: provider: provider.key) (
          filterAttrs (name: _: providers.${name}.enable) generated
        )
      );
    }
    # The settings of each provider, set when it is enabled
    // mapAttrs' (
      name: provider:
      nameValuePair provider.key (
        mapAttrs' (
          option: setting:
          nameValuePair setting (mkIf providers.${name}.enable (mkDefault providers.${name}.${option}))
        ) provider.settings
      )
    ) generated;
  };
}
