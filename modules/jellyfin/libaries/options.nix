{ config, lib, ... }:
with lib;
let
  animeDirs = unique (
    optionals (config.nixflix.sonarr-anime.enable or false) config.nixflix.sonarr-anime.mediaDirs
    ++ optionals (
      (config.nixflix.sonarr.enable or false) && config.nixflix.sonarr.anime.enable
    ) config.nixflix.sonarr.anime.mediaDirs
  );
  animeMovieDirs = unique (
    optionals (config.nixflix.radarr-anime.enable or false) config.nixflix.radarr-anime.mediaDirs
    ++ optionals (
      (config.nixflix.radarr.enable or false) && config.nixflix.radarr.anime.enable
    ) config.nixflix.radarr.anime.mediaDirs
  );

  typeOptionsModule = types.submodule {
    options = {
      type = mkOption {
        type = types.str;
        description = "The content type (e.g., 'Movie', 'Series', 'Season', 'Episode', 'MusicAlbum', 'MusicArtist', 'Audio')";
        example = "Movie";
      };
      metadataFetchers = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "List of metadata fetchers to enable for this type";
      };
      metadataFetcherOrder = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Order in which to use metadata fetchers";
      };
      imageFetchers = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "List of image fetchers to enable for this type";
      };
      imageFetcherOrder = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Order in which to use image fetchers";
      };
      imageOptions = mkOption {
        type = types.listOf (
          types.submodule {
            options = {
              type = mkOption {
                type = types.enum [
                  "Primary"
                  "Art"
                  "Backdrop"
                  "Banner"
                  "Logo"
                  "Thumb"
                  "Disc"
                  "Box"
                  "Screenshot"
                  "Menu"
                  "Chapter"
                  "BoxRear"
                  "Profile"
                ];
                description = "The image type";
              };
              limit = mkOption {
                type = types.int;
                default = 0;
                description = "Maximum number of images of this type (0 for unlimited)";
              };
              minWidth = mkOption {
                type = types.int;
                default = 0;
                description = "Minimum width for images of this type";
              };
            };
          }
        );
        default = [ ];
        description = "Image download options for this type";
      };
    };
  };

  libraryModule = types.submodule {
    options = {
      collectionType = mkOption {
        type = types.enum [
          "movies"
          "tvshows"
          "music"
          "musicvideos"
          "homevideos"
          "boxsets"
          "books"
          "mixed"
        ];
        description = ''
          The type of media library.

          - movies: Movie library
          - tvshows: TV Shows library
          - music: Music library
          - musicvideos: Music Videos library
          - homevideos: Home Videos (and Photos) library
          - boxsets: Box Sets library
          - books: Books library
          - mixed: Mixed Movies and TV Shows library
        '';
        example = "movies";
      };

      paths = mkOption {
        type = types.listOf types.str;
        description = "List of media folder paths for this library";
        example = [
          "/mnt/movies"
          "/media/films"
        ];
      };

      enabled = mkOption {
        type = types.bool;
        default = true;
        description = "Whether this library is enabled";
      };

      enablePhotos = mkOption {
        type = types.bool;
        default = true;
        description = "Enable photo support in this library";
      };

      enableRealtimeMonitor = mkOption {
        type = types.bool;
        default =
          !any (s: config.nixflix.notif.jellyfin.${s}.enable) [
            "sonarr"
            "sonarr-anime"
            "radarr"
            "radarr-anime"
            "lidarr"
          ];
        description = "Monitor the library folders for file changes in real-time";
      };

      enableLUFSScan = mkOption {
        type = types.bool;
        default = true;
        description = "Enable LUFS (Loudness Units Full Scale) audio normalization scanning";
      };

      enableChapterImageExtraction = mkOption {
        type = types.bool;
        default = true;
        description = "Extract chapter images from video files";
      };

      extractChapterImagesDuringLibraryScan = mkOption {
        type = types.bool;
        default = true;
        description = "Extract chapter images during library scan (vs on-demand)";
      };

      enableTrickplayImageExtraction = mkOption {
        type = types.bool;
        default = true;
        description = "Extract trickplay images (thumbnails for seeking)";
      };

      extractTrickplayImagesDuringLibraryScan = mkOption {
        type = types.bool;
        default = true;
        description = "Extract trickplay images during library scan (vs on-demand)";
      };

      saveLocalMetadata = mkOption {
        type = types.bool;
        default = true;
        description = "Save metadata to .nfo files alongside media";
      };

      enableAutomaticSeriesGrouping = mkOption {
        type = types.bool;
        default = true;
        description = "Automatically group series together";
      };

      enableEmbeddedTitles = mkOption {
        type = types.bool;
        default = true;
        description = "Use embedded titles from media files";
      };

      enableEmbeddedExtrasTitles = mkOption {
        type = types.bool;
        default = true;
        description = "Use embedded titles for extras";
      };

      enableEmbeddedEpisodeInfos = mkOption {
        type = types.bool;
        default = true;
        description = "Use embedded episode information from media files";
      };

      automaticRefreshIntervalDays = mkOption {
        type = types.int;
        default = 0;
        description = "Days between automatic metadata refreshes (0 to disable)";
      };

      preferredMetadataLanguage = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Preferred language for metadata (e.g., 'en', 'fr', 'de')";
        example = "en";
      };

      metadataCountryCode = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Country code for metadata (e.g., 'US', 'GB', 'FR')";
        example = "US";
      };

      seasonZeroDisplayName = mkOption {
        type = types.str;
        default = "Specials";
        description = "Display name for season 0 (specials)";
      };

      metadataSavers = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "List of metadata savers to enable";
      };

      disabledLocalMetadataReaders = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "List of local metadata readers to disable";
      };

      localMetadataReaderOrder = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Order in which to use local metadata readers";
      };

      disabledSubtitleFetchers = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "List of subtitle fetchers to disable";
      };

      subtitleFetcherOrder = mkOption {
        type = types.listOf types.str;
        default =
          lib.optional config.nixflix.jellyfin.plugins."Open Subtitles".enable "Open Subtitles"
          ++ lib.optional config.nixflix.jellyfin.plugins."subbuzz".enable "subbuzz";
        defaultText = literalExpression ''
          lib.optional config.nixflix.jellyfin.plugins."Open Subtitles".enable "Open Subtitles"
          ++ lib.optional config.nixflix.jellyfin.plugins."subbuzz".enable "subbuzz";
        '';
        description = "Order in which to use subtitle fetchers";
      };

      skipSubtitlesIfEmbeddedSubtitlesPresent = mkOption {
        type = types.bool;
        default = true;
        description = "Keeping text versions of subtitles will result in more efficient delivery and decrease the likelihood of video transcoding.";
      };

      skipSubtitlesIfAudioTrackMatches = mkOption {
        type = types.bool;
        default = false;
        description = "Uncheck this to ensure all videos have subtitles, regardless of audio language.";
      };

      subtitleDownloadLanguages = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Languages to download subtitles for";
        example = [
          "eng"
          "fra"
        ];
      };

      requirePerfectSubtitleMatch = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Requiring a perfect match will filter subtitles to include only those that have been tested and verified with your exact video file.
          Unchecking this will increase the likelihood of subtitles being downloaded, but will increase the chances of mistimed or incorrect subtitle text.

          Default is `false` because the requirements are pretty strict and make it difficult to actually find any subtitles at all.
        '';
      };

      saveSubtitlesWithMedia = mkOption {
        type = types.bool;
        default = true;
        description = "Save downloaded subtitles alongside media files";
      };

      allowEmbeddedSubtitles = mkOption {
        type = types.enum [
          "AllowAll"
          "AllowText"
          "AllowImage"
          "AllowNone"
        ];
        default = "AllowAll";
        description = ''
          Control which types of embedded subtitles to allow:

          - AllowAll: Allow all embedded subtitles
          - AllowText: Allow only text-based embedded subtitles
          - AllowImage: Allow only image-based embedded subtitles
          - AllowNone: Don't allow any embedded subtitles
        '';
      };

      saveLyricsWithMedia = mkOption {
        type = types.bool;
        default = false;
        description = "Save downloaded lyrics alongside media files";
      };

      disabledLyricFetchers = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "List of lyric fetchers to disable";
      };

      lyricFetcherOrder = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Order in which to use lyric fetchers";
      };

      disabledMediaSegmentProviders = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "List of media segment providers to disable";
      };

      mediaSegmentProviderOrder = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Order in which to use media segment providers";
      };

      saveTrickplayWithMedia = mkOption {
        type = types.bool;
        default = false;
        description = "Save trickplay images alongside media files";
      };

      preferNonstandardArtistsTag = mkOption {
        type = types.bool;
        default = false;
        description = "Prefer non-standard artist tags in music files";
      };

      useCustomTagDelimiters = mkOption {
        type = types.bool;
        default = false;
        description = "Use custom tag delimiters for parsing metadata";
      };

      customTagDelimiters = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Custom delimiters for parsing tags";
      };

      delimiterWhitelist = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Whitelist of delimiters to preserve";
      };

      automaticallyAddToCollection = mkOption {
        type = types.bool;
        default = false;
        description = "Automatically add items to collections based on metadata";
      };

      typeOptions = mkOption {
        type = types.listOf typeOptionsModule;
        default = [ ];
        description = "Content type-specific metadata and image fetcher configuration";
        example = [
          {
            type = "Movie";
            metadataFetchers = [
              "TheMovieDb"
              "The Open Movie Database"
            ];
            imageFetchers = [ "TheMovieDb" ];
          }
        ];
      };
    };
  };
in
{
  options.nixflix.jellyfin.libraries = mkOption {
    description = ''
      Jellyfin media libraries to manage declaratively. Libraries that are not declared here are
      deleted, also when this is empty. Media files and box set libraries are kept.

      By default, libraries are automatically created for enabled Arr services:

      - Shows: Created when Sonarr is enabled
      - Movies: Created when Radarr is enabled
      - Music: Created when Lidarr or Aurral is enabled, covering both of their folders.
        Real-time monitoring is on by default with Aurral, since nothing tells Jellyfin when
        Aurral downloads
      - Anime: Created when `nixflix.sonarr.anime.enable` is set and `nixflix.sonarr.anime.mediaDirs` is not empty or Sonarr Anime is enabled
      - Anime Movies: Created when `nixflix.radarr.anime.enable` is set and `nixflix.radarr.anime.mediaDirs` is not empty or Radarr Anime is enabled
      - YouTube: Created when Pinchflat is enabled, pointing at `nixflix.pinchflat.showsDir`
        (`<nixflix.pinchflat.mediaDir>/shows` by default). A TV shows library that reads
        Pinchflat's NFO files and posters, with no remote metadata or image fetchers for
        series, seasons and episodes. Give your Pinchflat sources the "Media Center" media
        profile preset as-is: it writes `/shows/<channel>/...`, so each channel is a show
        of the library. Turn on the preset's "Create NFO data" (behind Pinchflat's free
        "Pro" switch), or episodes get their titles from the file name alone. Pinchflat's
        "Music" preset writes `<mediaDir>/music/...`, which this library does not pick up.
        `typeOptions` is a list, so to change the YouTube fetchers set
        `nixflix.jellyfin.libraries.YouTube.typeOptions = lib.mkForce [ ... ];`;
        without `lib.mkForce` your entries are appended and Series appears twice.
        Seerr leaves it out via `nixflix.seerr.jellyfin.excludeLibraries`

      Default libraries can be removed with the following: `nixflix.jellyfin.libraries.Movies = lib.mkForce null;`
    '';
    type = types.attrsOf (types.nullOr libraryModule);
    default = { };
    example = {
      "Movies" = {
        collectionType = "movies";
        paths = [ "/mnt/movies" ];
        preferredMetadataLanguage = "en";
        metadataCountryCode = "US";
        enableRealtimeMonitor = true;
      };
      "Shows" = {
        collectionType = "tvshows";
        paths = [ "/mnt/tv" ];
        seasonZeroDisplayName = "Specials";
      };
      "Family Photos" = {
        collectionType = "homevideos";
        paths = [ "/mnt/photos" ];
        enablePhotos = true;
      };
    };
  };

  config.nixflix.jellyfin.libraries = {
    Shows = mkIf (config.nixflix.sonarr.enable or false) {
      collectionType = "tvshows";
      paths = config.nixflix.sonarr.mediaDirs;

      typeOptions = [
        {
          type = "Series";
          imageFetchers = [ "TheMovieDb" ];
          imageFetcherOrder = [ "TheMovieDb" ];
          metadataFetchers = [
            "TheMovieDb"
            "The Open Movie Database"
          ];
          metadataFetcherOrder = [
            "TheMovieDb"
            "The Open Movie Database"
          ];
        }
        {
          type = "Season";
          imageFetchers = [ "TheMovieDb" ];
          imageFetcherOrder = [ "TheMovieDb" ];
          metadataFetchers = [ "TheMovieDb" ];
          metadataFetcherOrder = [ "TheMovieDb" ];
        }
        {
          type = "Episode";
          imageFetchers = [
            "TheMovieDb"
            "The Open Movie Database"
            "Embedded Image Extractor"
            "Screen Grabber"
          ];
          imageFetcherOrder = [
            "TheMovieDb"
            "The Open Movie Database"
            "Embedded Image Extractor"
            "Screen Grabber"
          ];
          metadataFetchers = [
            "TheMovieDb"
            "The Open Movie Database"
          ];
          metadataFetcherOrder = [
            "TheMovieDb"
            "The Open Movie Database"
          ];
        }
      ];
    };

    Anime = mkIf (animeDirs != [ ]) {
      collectionType = "tvshows";
      paths = animeDirs;

      typeOptions = [
        {
          type = "Series";
          imageFetchers = [
            "AniDB"
            "AniSearch"
            "TheMovieDb"
          ];
          imageFetcherOrder = [
            "AniDB"
            "AniSearch"
            "TheMovieDb"
          ];
          metadataFetchers = [
            "AniDB"
            "AniSearch"
            "TheMovieDb"
            "The Open Movie Database"
          ];
          metadataFetcherOrder = [
            "AniDB"
            "AniSearch"
            "TheMovieDb"
            "The Open Movie Database"
          ];
        }
        {
          type = "Season";
          imageFetchers = [
            "AniDB"
            "AniSearch"
            "TheMovieDb"
          ];
          imageFetcherOrder = [
            "AniDB"
            "AniSearch"
            "TheMovieDb"
          ];
          metadataFetchers = [
            "AniDB"
            "TheMovieDb"
          ];
          metadataFetcherOrder = [
            "AniDB"
            "TheMovieDb"
          ];
        }
        {
          type = "Episode";
          imageFetchers = [
            "TheMovieDb"
            "The Open Movie Database"
            "Embedded Image Extractor"
            "Screen Grabber"
          ];
          imageFetcherOrder = [
            "TheMovieDb"
            "The Open Movie Database"
            "Embedded Image Extractor"
            "Screen Grabber"
          ];
          metadataFetchers = [
            "AniDB"
            "TheMovieDb"
            "The Open Movie Database"
          ];
          metadataFetcherOrder = [
            "AniDB"
            "TheMovieDb"
            "The Open Movie Database"
          ];
        }
      ];
    };

    "Anime Movies" = mkIf (animeMovieDirs != [ ]) {
      collectionType = "movies";
      paths = animeMovieDirs;

      typeOptions = [
        {
          type = "Movie";
          imageFetchers = [
            "TheMovieDb"
            "The Open Movie Database"
            "Embedded Image Extractor"
            "Screen Grabber"
          ];
          imageFetcherOrder = [
            "TheMovieDb"
            "The Open Movie Database"
            "Embedded Image Extractor"
            "Screen Grabber"
          ];
          metadataFetchers = [
            "TheMovieDb"
            "The Open Movie Database"
          ];
          metadataFetcherOrder = [
            "TheMovieDb"
            "The Open Movie Database"
          ];
        }
      ];
    };

    Movies = mkIf (config.nixflix.radarr.enable or false) {
      collectionType = "movies";
      paths = config.nixflix.radarr.mediaDirs;

      typeOptions = [
        {
          type = "Movie";
          imageFetchers = [
            "TheMovieDb"
            "The Open Movie Database"
            "Embedded Image Extractor"
            "Screen Grabber"
          ];
          imageFetcherOrder = [
            "TheMovieDb"
            "The Open Movie Database"
            "Embedded Image Extractor"
            "Screen Grabber"
          ];
          metadataFetchers = [
            "TheMovieDb"
            "The Open Movie Database"
          ];
          metadataFetcherOrder = [
            "TheMovieDb"
            "The Open Movie Database"
          ];
        }
      ];
    };

    Music = mkIf ((config.nixflix.lidarr.enable or false) || (config.nixflix.aurral.enable or false)) {
      collectionType = "music";
      paths = unique (
        optionals (config.nixflix.lidarr.enable or false) config.nixflix.lidarr.mediaDirs
        ++ optional (config.nixflix.aurral.enable or false) config.nixflix.aurral.libraryDir
      );
      enableRealtimeMonitor = mkIf (config.nixflix.aurral.enable or false) (mkDefault true);
    };

    # Pinchflat's "Media Center" profile lays a channel out as a show with
    # season-by-year folders and writes tvshow.nfo/episode NFOs keyed by YouTube
    # ID, so this is a tvshows library read from those NFOs. Remote fetchers are
    # listed empty on purpose: a type with no typeOptions entry falls back to
    # Jellyfin's defaults, which would match channels against TMDB/OMDb.
    YouTube = mkIf (config.nixflix.pinchflat.enable or false) {
      collectionType = "tvshows";
      paths = [ config.nixflix.pinchflat.showsDir ];
      # Nothing tells Jellyfin when Pinchflat downloads (unlike the Starr
      # notifications), so watch the folder instead of waiting for a scheduled scan
      enableRealtimeMonitor = mkDefault true;

      typeOptions = [
        {
          type = "Series";
          imageFetchers = [ ];
          imageFetcherOrder = [ ];
          metadataFetchers = [ ];
          metadataFetcherOrder = [ ];
        }
        {
          type = "Season";
          imageFetchers = [ ];
          imageFetcherOrder = [ ];
          metadataFetchers = [ ];
          metadataFetcherOrder = [ ];
        }
        {
          type = "Episode";
          imageFetchers = [
            "Embedded Image Extractor"
            "Screen Grabber"
          ];
          imageFetcherOrder = [
            "Embedded Image Extractor"
            "Screen Grabber"
          ];
          metadataFetchers = [ ];
          metadataFetcherOrder = [ ];
        }
      ];
    };
  };
}
