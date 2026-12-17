{ lib, config }:
let
  cfg = config.nixflix;

  # --- Caddy helpers ---
  inherit (cfg.caddy) tls;
  tlsDirective =
    if tls.enable && tls.certFile != null then
      "tls ${tls.certFile} ${tls.keyFile}"
    else if tls.enable && tls.internal then
      "tls internal"
    else
      "";

  # When TLS is disabled, prefix with http:// to prevent Caddy from
  # automatically enabling HTTPS. "tls off" is not valid Caddyfile syntax.
  caddyHostPrefix = if !tls.enable then "http://" else "";

  # --- Shared theme.park helpers ---
  themeParkUrl = service: "https://theme-park.dev/css/base/${service}/${cfg.theme.name}.css";

  # Services that inject the stylesheet into <head> instead of <body>
  themeParkTags = {
    overseerr = "</head>";
    sabnzbd = "</head>";
  };

  mkNginxVirtualHost =
    {
      port,
      upstreamHost ? "127.0.0.1",
      themeParkService ? null,
      extraConfig ? "",
      stripHeaders ? [ ],
      websocketUpgrade ? false,
      disableBuffering ? false,
      largeResponseHeaders ? false,
      overwriteForwardedFor ? false,
    }:
    let
      themeParkTag =
        if themeParkService == null then "</body>" else themeParkTags.${themeParkService} or "</body>";
      themeConfig = lib.optionalString (themeParkService != null && cfg.theme.enable) ''
        proxy_set_header Accept-Encoding "";
        sub_filter '${themeParkTag}' '<link rel="stylesheet" type="text/css" href="${themeParkUrl themeParkService}">${themeParkTag}';
        sub_filter_once on;
      '';
      hideHeaders = lib.concatMapStringsSep "\n" (h: ''proxy_hide_header "${h}";'') stripHeaders;
      bufferingConfig = lib.optionalString disableBuffering ''
        proxy_buffering off;
      '';
      # e.g. Radarr/Sonarr OIDC sign-in sets a chunked login cookie larger than nginx's 4K/8K default
      headerBufferConfig = lib.optionalString largeResponseHeaders ''
        proxy_buffer_size 32k;
        proxy_buffers 8 32k;
        proxy_busy_buffers_size 64k;
      '';
      # recommendedProxySettings, but without the client's own X-Forwarded-For
      forwardedHeaderConfig = lib.optionalString overwriteForwardedFor ''
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-Host $host;
        proxy_set_header X-Forwarded-Server $hostname;
      '';
    in
    lib.mkIf cfg.nginx.enable {
      inherit (cfg.nginx) forceSSL;
      useACMEHost = if cfg.nginx.enableACME then cfg.nginx.domain else null;
      sslCertificate = lib.mkIf (cfg.nginx.sslCertificate != null) cfg.nginx.sslCertificate;
      sslCertificateKey = lib.mkIf (cfg.nginx.sslCertificateKey != null) cfg.nginx.sslCertificateKey;

      locations."/" = {
        proxyPass = "http://${upstreamHost}:${toString port}";
        recommendedProxySettings = !overwriteForwardedFor;
        proxyWebsockets = websocketUpgrade;
        extraConfig = ''
          proxy_redirect off;
          ${bufferingConfig}
          ${headerBufferConfig}
          ${forwardedHeaderConfig}
          ${hideHeaders}
          ${themeConfig}
          ${extraConfig}
        '';
      };
    };

  mkCaddyVirtualHost =
    {
      port,
      upstreamHost ? "127.0.0.1",
      themeParkService ? null,
      extraConfig ? "",
      stripHeaders ? [ ],
      disableBuffering ? false,
    }:
    let
      themeParkTag =
        if themeParkService == null then "</body>" else themeParkTags.${themeParkService} or "</body>";

      subdirectives =
        lib.optional (themeParkService != null && cfg.theme.enable) "header_up -Accept-Encoding"
        ++ lib.optional disableBuffering "flush_interval -1"
        ++ lib.map (h: "header_down -${h}") stripHeaders;

      reverseProxyMatcher = "http://${upstreamHost}:${toString port}";

      reverseProxyBlock =
        if subdirectives == [ ] then
          "reverse_proxy ${reverseProxyMatcher}"
        else
          ''
            reverse_proxy ${reverseProxyMatcher} {
              ${lib.concatStringsSep "\n  " subdirectives}
            }
          '';

    in
    lib.mkIf cfg.caddy.enable {
      extraConfig = ''
        ${tlsDirective}

        ${reverseProxyBlock}

        ${lib.optionalString (themeParkService != null && cfg.theme.enable) ''
          replace {
            ${themeParkTag} "<link rel=\"stylesheet\" type=\"text/css\" href=\"${themeParkUrl themeParkService}\">${themeParkTag}"
          }
        ''}

        ${extraConfig}
      '';
    };
in
{
  ## Returns a NixOS config fragment with nginx, caddy, and hosts entries
  ## for a single reverse-proxied service.
  mkVirtualHost =
    {
      hostname,
      expose,
      port,
      upstreamHost ? "127.0.0.1",
      themeParkService ? null,
      extraConfig ? "",
      stripHeaders ? [ ],
      websocketUpgrade ? false,
      disableBuffering ? false,
      largeResponseHeaders ? false,
      overwriteForwardedFor ? false,
    }:
    let
      proxyArgs = {
        inherit
          port
          upstreamHost
          themeParkService
          extraConfig
          stripHeaders
          disableBuffering
          ;
      };
    in
    {
      services.nginx.virtualHosts.${hostname} = lib.mkIf expose (
        mkNginxVirtualHost (
          proxyArgs // { inherit websocketUpgrade largeResponseHeaders overwriteForwardedFor; }
        )
      );

      services.caddy.virtualHosts."${caddyHostPrefix}${hostname}" = lib.mkIf expose (
        mkCaddyVirtualHost proxyArgs
      );

      networking.hosts = lib.mkIf (
        expose && cfg.reverseProxy.enable && cfg.reverseProxy.addHostsEntries
      ) { "127.0.0.1" = [ hostname ]; };
    };
}
