_: {
  projectRootFile = "flake.nix";
  settings.excludes = [
    "docs/examples/*.md"
    "**/index.md"
  ];
  programs.mdformat = {
    enable = true;
    plugins = ps: [ ps.mdformat-gfm ];
    settings.wrap = 120;
    # Its text is copied to GitHub releases, which show every line break
    excludes = [ "CHANGELOG.md" ];
  };
  programs.black.enable = true;
  programs.nixfmt = {
    enable = true;
    strict = true;
    priority = 1;
  };
  programs.deadnix.enable = true;
  programs.statix.enable = true;
  programs.actionlint.enable = true;
  programs.yamlfmt = {
    enable = true;
    settings.formatter.retain_line_breaks_single = true;
  };
}
