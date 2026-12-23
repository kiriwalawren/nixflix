{ pkgs, lib, ... }:
let
  plan = import ../../modules/seerr/overrideRules/plan.nix { inherit lib; };
  jq = "${pkgs.jq}/bin/jq";

  rule =
    args:
    {
      service = "Radarr";
      keywords = [ ];
      genres = [ ];
      languages = [ ];
      qualityProfile = null;
      rootFolder = null;
      tags = [ ];
    }
    // args;

  service = {
    server.id = 3;
    profiles = [
      {
        id = 1;
        name = "HD-1080p";
      }
      {
        id = 2;
        name = "[Anime] Remux-1080p";
      }
    ];
    rootFolders = [
      { path = "/media/movies/"; }
      { path = "/media/movies-anime"; }
    ];
    tags = [
      {
        id = 4;
        label = "anime";
      }
      {
        id = 5;
        label = "kids";
      }
    ];
  };

  names = {
    keywords.anime = 210024;
    genres.radarr.animation = 16;
  };

  resolve =
    rules:
    "echo ${lib.escapeShellArg (builtins.toJSON service)} | ${jq} --argjson names ${lib.escapeShellArg (builtins.toJSON names)} ${
      plan.resolve {
        field = "radarrServiceId";
        rules = lib.imap1 (index: r: r // { inherit index; }) rules;
      }
    }";

  lookUp' =
    genreNames: languageCodes: tmdb:
    "echo ${lib.escapeShellArg (builtins.toJSON tmdb)} | ${jq} ${
      plan.names { inherit genreNames languageCodes; }
    }";
  lookUp = genreNames: lookUp' genreNames [ ];

  movieGenres = [
    {
      id = 16;
      name = "Animation";
    }
    {
      id = 28;
      name = "Action";
    }
  ];

  diff =
    existing: desired:
    "echo ${lib.escapeShellArg (builtins.toJSON existing)} | ${jq} --argjson desired ${lib.escapeShellArg (builtins.toJSON desired)} ${plan.diff}";

  expect = what: expected: command: ''
    got=$(${command} | ${jq} -cS .)
    want=$(echo ${lib.escapeShellArg (builtins.toJSON expected)} | ${jq} -cS .)
    if [ "$got" != "$want" ]; then
      echo "FAIL: ${what}"
      echo "  expected: $want"
      echo "  got:      $got"
      exit 1
    fi
  '';

  resolved = {
    radarrServiceId = 3;
    sonarrServiceId = null;
    users = null;
    genre = "16";
    language = "ja|ko";
    keywords = "210024";
    profileId = 2;
    rootFolder = "/media/movies-anime";
    tags = "4,5";
  };
in
{
  seerr-override-rules = pkgs.runCommand "unit-test-seerr-override-rules" { } ''
    ${expect "a rule is resolved to Seerr's form"
      {
        rules = [ resolved ];
        warnings = [ ];
      }
      (resolve [
        (rule {
          keywords = [ 210024 ];
          genres = [ 16 ];
          languages = [
            "ja"
            "ko"
          ];
          qualityProfile = "[Anime] Remux-1080p";
          rootFolder = "/media/movies-anime";
          tags = [
            "anime"
            "kids"
          ];
        })
      ])
    }

    ${expect "keyword and genre names are replaced by their IDs, ignoring case"
      {
        rules = [ resolved ];
        warnings = [ ];
      }
      (resolve [
        (rule {
          keywords = [ "Anime" ];
          genres = [ "animation" ];
          languages = [
            "ja"
            "ko"
          ];
          qualityProfile = "[Anime] Remux-1080p";
          rootFolder = "/media/movies-anime";
          tags = [
            "anime"
            "kids"
          ];
        })
      ])
    }

    ${expect "names found once are mapped in lower case"
      {
        keywords.anime = 210024;
        genres.radarr = {
          animation = 16;
          action = 28;
        };
        errors = [ ];
      }
      (
        lookUp { radarr = [ "animation" ]; } {
          keywords.Anime = [ 210024 ];
          genres.radarr = movieGenres;
        }
      )
    }

    ${expect "a language code that TMDB does not have is an error"
      {
        keywords = { };
        genres = { };
        errors = [ "Error: TMDB has no language with the ISO 639-1 code jp" ];
      }
      (
        lookUp' { } [ "ja" "jp" ] {
          keywords = { };
          genres = { };
          languages = [
            {
              iso_639_1 = "ja";
              english_name = "Japanese";
            }
          ];
        }
      )
    }

    ${expect "a keyword name with no or several matches, and an unknown genre, are errors"
      {
        keywords = { };
        genres.radarr = {
          animation = 16;
          action = 28;
        };
        errors = [
          "Error: TMDB has no keyword named nothing. Use its ID, which is in the address of the keyword on themoviedb.org"
          "Error: TMDB has 2 keywords named twice, with the IDs 1, 2. Use one of the IDs"
          "Error: TMDB has no movie genre named Western. Its movie genres are: Animation, Action"
        ];
      }
      (
        lookUp { radarr = [ "Western" ]; } {
          keywords = {
            nothing = [ ];
            twice = [
              1
              2
            ];
          };
          genres.radarr = movieGenres;
        }
      )
    }

    ${expect "unset fields are null, and root folders match without a trailing slash"
      {
        rules = [
          {
            radarrServiceId = 3;
            sonarrServiceId = null;
            users = null;
            genre = null;
            language = null;
            keywords = "210024";
            profileId = null;
            rootFolder = "/media/movies";
            tags = null;
          }
        ];
        warnings = [ ];
      }
      (resolve [
        (rule {
          keywords = [ 210024 ];
          rootFolder = "/media/movies";
        })
      ])
    }

    ${expect "a rule with a missing profile, root folder or tag is skipped"
      {
        rules = [ ];
        warnings = [
          "Warning: skipping override rule 1 (for Radarr), its quality profile Ultra does not exist"
          "Warning: skipping override rule 2 (for Radarr), its root folder /elsewhere, tag missing does not exist"
        ];
      }
      (resolve [
        (rule {
          keywords = [ 210024 ];
          qualityProfile = "Ultra";
        })
        (rule {
          genres = [ 16 ];
          rootFolder = "/elsewhere";
          tags = [ "missing" ];
        })
      ])
    }

    ${expect "matching rules are kept, others are deleted, missing ones are created"
      {
        delete = [ 7 ];
        create = [ (resolved // { tags = null; }) ];
      }
      (
        diff
          [
            (resolved // { id = 6; })
            (
              resolved
              // {
                id = 7;
                genre = "";
              }
            )
          ]
          [
            resolved
            (resolved // { tags = null; })
          ]
      )
    }

    ${expect "a duplicate of a declared rule is deleted"
      {
        delete = [ 7 ];
        create = [ ];
      }
      (
        diff
          [
            (resolved // { id = 6; })
            (resolved // { id = 7; })
          ]
          [ resolved ]
      )
    }

    echo PASS > $out
  '';
}
