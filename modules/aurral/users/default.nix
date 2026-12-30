{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../../lib/readyTargets.nix { app = "aurral"; };
  secrets = import ../../../lib/secrets { inherit lib; };
  inherit (config) nixflix;
  cfg = nixflix.aurral;

  mkRetry = import ../../../lib/mkRetry.nix { inherit lib; };
  apiUtil = import ../apiUtil.nix { inherit lib pkgs cfg; };
  inherit (apiUtil) apiCall;
  jq = "${pkgs.jq}/bin/jq";

  usersWithoutPassword = attrNames (filterAttrs (_: user: user.password == null) cfg.settings.users);

  usersWithListenbrainzUrlOnly = attrNames (
    filterAttrs (
      _: user: user.listenbrainz.url != null && user.listenbrainz.token == null
    ) cfg.settings.users
  );

  anyListenbrainzToken = any (user: user.listenbrainz.token != null) (attrValues cfg.settings.users);

  # The /me endpoints reject the API key, so these requests sign in as the user
  configureListenbrainz =
    name: userCfg:
    let
      lb = userCfg.listenbrainz;
      authJq = secrets.mkJqSecretArgs { inherit (userCfg) password; };
      tokenJq = secrets.mkJqSecretArgs { inherit (lb) token; };
      usernameJq = secrets.mkJqSecretArgs { inherit (lb) username; };

      setUsername = payload: ''
        PAYLOAD=$(${payload})
        check_response "set ListenBrainz username of user ${name}" \
          "$(user_call PATCH /users/me/listening-history "$PAYLOAD")"
      '';

      linkToken = ''
        PAYLOAD=$(${jq} -n ${tokenJq.flagsString} --arg url ${escapeShellArg (toString lb.url)} \
          '{ token: ${tokenJq.refs.token}, url: $url }')
        check_response "link ListenBrainz for user ${name}" \
          "$(user_call PUT /scrobbling/listenbrainz/link "$PAYLOAD")"
      '';

      # Only fills in what is unset, so a declared username goes first and the token's account cannot take its place
      applyMutable = ''
        ${optionalString (lb.username != null) ''
          if [ -z "$(echo "$BODY" | ${jq} -r '.listenbrainz // empty')" ]; then
            ${setUsername "${jq} -n ${usernameJq.flagsString} '{ listenbrainz: ${usernameJq.refs.username} }'"}
            echo "Set ListenBrainz username"
          fi
        ''}
        ${optionalString (lb.token != null) ''
          check_response "fetch ListenBrainz link of user ${name}" \
            "$(user_call GET /scrobbling/listenbrainz/link)"
          if [ "$(echo "$BODY" | ${jq} -r '.connected')" != true ]; then
            ${linkToken}
            echo "Linked ListenBrainz"
          fi
        ''}
      '';

      # Makes Aurral match the declaration, also clearing what is null. With a token for
      # the default server and no username, the username is the token's account, as Aurral sets it.
      applyImmutable = ''
        ${
          if lb.token != null then
            ''
              ${linkToken}
              LINK_BODY="$BODY"
            ''
          else
            ''
              check_response "unlink ListenBrainz for user ${name}" \
                "$(user_call DELETE /scrobbling/listenbrainz/link)"
            ''
        }
        ${setUsername (
          if lb.username != null then
            "${jq} -n ${usernameJq.flagsString} '{ listenbrainz: ${usernameJq.refs.username} }'"
          else if lb.token != null && lb.url == null then
            ''echo "$LINK_BODY" | ${jq} -c '{ listenbrainz: (.displayName // null) }' ''
          else
            "${jq} -n '{ listenbrainz: null }'"
        )}
        echo "Applied ListenBrainz settings"
      '';

      apply = ''
        check_response "fetch listening history of user ${name}" \
          "$(user_call GET /users/me/listening-history)"
        ${if userCfg.mutable then applyMutable else applyImmutable}
      '';
    in
    optionalString (lb.token != null || lb.username != null || !userCfg.mutable) ''
      ${jq} -rn ${authJq.flagsString} --arg username ${escapeShellArg userCfg.username} \
        '"Basic " + (($username + ":" + ${authJq.refs.password}) | @base64)' > "$AUTH_FILE"

      RESPONSE=$(user_call GET /users/me/listening-history)
      if [ "$(echo "$RESPONSE" | tail -n1)" = 401 ]; then
        echo "Aurral rejected the declared password of user "${escapeShellArg userCfg.username}", so its ListenBrainz settings cannot be applied. The password was probably changed in the Aurral UI; update nixflix.aurral.settings.users."${escapeShellArg name}".password to match." >&2
        exit 1
      fi
      check_response "fetch listening history of user ${name}" "$RESPONSE"

      ${
        # Aurral checks the token with the ListenBrainz server
        if lb.token != null then
          mkRetry { what = "apply the ListenBrainz settings of Aurral user ${name}"; } apply
        else
          apply
      }
    '';

  configureUser =
    name: userCfg:
    let
      userJq = secrets.mkJqSecretArgs { inherit (userCfg) password; };
      permissionsJson = escapeShellArg (builtins.toJSON userCfg.permissions);
    in
    ''
      echo "Processing Aurral user: "${escapeShellArg userCfg.username}
      EXISTING_USER=$(echo "$USERS_JSON" | ${jq} -c --arg name ${escapeShellArg userCfg.username} \
        'first(.[] | select(.username | ascii_downcase == ($name | ascii_downcase))) // empty')

      if [ -z "$EXISTING_USER" ]; then
        PAYLOAD=$(${jq} -n \
          ${userJq.flagsString} \
          --arg username ${escapeShellArg userCfg.username} \
          --arg role ${escapeShellArg userCfg.role} \
          --argjson permissions ${permissionsJson} \
          '{ username: $username, password: ${userJq.refs.password}, role: $role, permissions: $permissions }')
        check_response "create user ${name}" "$(${apiCall "POST" "/users" "$PAYLOAD"})"
        echo "Created user"
      ${
        if userCfg.mutable then
          ''
            else
              echo "User exists and mutable = true, skipping"
          ''
        else
          ''
            else
              USER_ID=$(echo "$EXISTING_USER" | ${jq} -r '.id')
              PAYLOAD=$(${jq} -n \
                --arg role ${escapeShellArg userCfg.role} \
                --argjson permissions ${permissionsJson} \
                '{ role: $role, permissions: $permissions }')
              check_response "update user ${name}" "$(${apiCall "PATCH" "/users/$USER_ID" "$PAYLOAD"})"
              echo "Updated user (mutable = false)"
          ''
      }
      fi
      ${configureListenbrainz name userCfg}
    '';
in
{
  imports = [ ./options.nix ];

  config = mkIf (nixflix.enable && cfg.enable) {
    assertions = [
      {
        assertion = usersWithoutPassword == [ ];
        message = "Aurral users must have a password set in `nixflix.aurral.settings.users`, because Aurral cannot create a user without one. Missing: ${concatStringsSep ", " usersWithoutPassword}";
      }
      {
        assertion = usersWithListenbrainzUrlOnly == [ ];
        message = "Aurral users with `listenbrainz.url` set must also set `listenbrainz.token`, because the URL only applies to the token. Missing: ${concatStringsSep ", " usersWithListenbrainzUrlOnly}";
      }
    ];

    systemd.services.aurral-users = ready.mkSettingsService {
      description = "Configure Aurral users via API";
      aliases = [ "aurral-users-config.service" ];
      # Aurral checks ListenBrainz tokens with the ListenBrainz server
      after = optional anyListenbrainzToken "network-online.target";
      wants = optional anyListenbrainzToken "network-online.target";
      # Bounds the ListenBrainz retries, see docs/adrs/0007-bounded-retries.md
      serviceConfig = optionalAttrs anyListenbrainzToken { TimeoutStartSec = 120; };

      script = ''
        set -euo pipefail

        ${apiUtil.preamble}

        AUTH_FILE=$(mktemp)
        _CURL_CLEANUP_FILES="''${_CURL_CLEANUP_FILES:-} $AUTH_FILE"
        trap 'rm -f $_CURL_CLEANUP_FILES' EXIT

        # METHOD PATH [JSON]: like apiCall, but signed in as the user whose Basic credentials are in AUTH_FILE
        # The body file is removed here, because the EXIT trap does not see files made in mkRetry's subshell
        user_call() {
          local args=() data_file="" rc=0
          if [ $# -ge 3 ]; then
            data_file=$(mktemp)
            printf '%s' "$3" > "$data_file"
            args=(-H "Content-Type: application/json" --data-binary "@$data_file")
          fi
          ${pkgs.curl}/bin/curl -s --max-time 30 --variable "auth@$AUTH_FILE" --expand-header "Authorization: {{auth:trim}}" \
            -X "$1" "''${args[@]}" -w "\n%{http_code}" "$BASE_URL/api$2" || rc=$?
          [ -z "$data_file" ] || rm -f "$data_file"
          return "$rc"
        }

        check_response "fetch users" "$(${apiCall "GET" "/users" null})"
        USERS_JSON="$BODY"

        ${concatStringsSep "\n" (mapAttrsToList configureUser cfg.settings.users)}

        echo "Aurral user configuration completed successfully"
      '';
    };
  };
}
