{
  config,
  pkgs,
  lib,
  ...
}:

with lib;
let
  secrets = import ../../lib/secrets { inherit lib; };
  network = import ../../lib/network.nix {
    inherit lib config;
    app = "bazarr";
    name = "Bazarr";
  };
  cfg = config.nixflix.bazarr;
  settingsOptions = {
    general = {
      ip = network.mkBindAddressOption "Bind address for Bazarr Web UI.";
      port = mkOption {
        type = types.port;
        description = "Port Number";
        default = 6767;
      };
    };
    auth = {
      type = mkOption {
        type = types.nullOr (
          types.enum [
            "basic"
            "form"
            "oidc"
          ]
        );
        default = null;
        description = ''
          How Bazarr's web UI asks users to log in:

          - `null`: no login. Anyone who can reach the web UI can use it, and
            the page also gives them the API key.
          - `"basic"`: HTTP basic authentication (the browser's login prompt).
          - `"form"`: Bazarr's own login page.
          - `"oidc"`: single sign-on through an OpenID Connect provider,
            configured with the `auth.oidc_*` settings.

          `"basic"` and `"form"` need `auth.username` and `auth.password`.
          Bazarr only enforces this when settings are saved in its web UI, not
          at startup, so without them nobody can log in.

          The API always requires `auth.apikey`, whatever this is set to.
        '';
      };
      apikey = secrets.mkSecretOption {
        default = null;
        description = ''
          API key for Bazarr. Can be created by running:

          ```bash
          openssl rand -hex 16
          ```
        '';
      };
      username = secrets.mkSecretOption {
        default = null;
        nullable = true;
        description = "Username for Bazarr";
      };
      password = secrets.mkSecretOption {
        default = null;
        nullable = true;
        description = ''
          Password hash for Bazarr web UI login.
          Nixflix does not hash this value; supply a salted PBKDF2 hash in the
          format Bazarr stores (`pbkdf2:sha256:600000$<salt>$<hash>`).

          You can generate a hash with:
          ```bash
          nix run nixpkgs#python3 -- -c 'import getpass, hashlib, secrets; pw = getpass.getpass().encode(); salt = secrets.token_hex(8); print("pbkdf2:sha256:600000$" + salt + "$" + hashlib.pbkdf2_hmac("sha256", pw, salt.encode(), 600000).hex())'
          ```

          Or set the password once in Bazarr's web UI and copy `auth.password`
          from `config.yaml`.
        '';
      };
    };
  };
in
{
  options.nixflix.bazarr = {
    enable = mkEnableOption "Bazarr";
    package = mkPackageOption pkgs "bazarr" { };

    user = mkOption {
      type = types.str;
      default = "bazarr";
      description = "User under which Bazarr runs.";
    };

    group = mkOption {
      type = types.str;
      default = "media";
      description = "Group under which Bazarr runs.";
    };

    dataDir = mkOption {
      type = types.path;
      default = "${config.nixflix.stateDir}/bazarr";
      defaultText = literalExpression ''"''${nixflix.stateDir}/bazarr"'';
      description = "Directory containing Bazarr state.";
    };

    connectionAddress = network.mkConnectionAddressOption cfg.settings.general.ip;

    settings = mkOption {
      type = types.submodule {
        freeformType = (pkgs.formats.yaml { }).type;
        options = settingsOptions;
      };
      description = ''
        See https://github.com/morpheus65535/bazarr/blob/master/bazarr/app/config.py
      '';
      default = { };
    };
  };
}
