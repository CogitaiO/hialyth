// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Hialyth';

  @override
  String get libraryTitle => 'Library';

  @override
  String get libraryAllTitles => 'All titles';

  @override
  String get libraryWatching => 'Watching';

  @override
  String get libraryPlanned => 'Planned';

  @override
  String get libraryCompleted => 'Completed';

  @override
  String get libraryDropped => 'Dropped';

  @override
  String get libraryCollections => 'My collections';

  @override
  String get librarySettings => 'Settings';

  @override
  String get libraryModeTooltip => 'Mode: Anime\n(Click to switch)';

  @override
  String get librarySearchHint => 'Search...';

  @override
  String get libraryNoCollections => 'You don\'t have any collections yet';

  @override
  String get libraryNothingFound => 'Nothing found';

  @override
  String get libraryAddFolder => 'Add folder';

  @override
  String get animeFolders => 'Anime folders';

  @override
  String get animeRescan => 'Rescan Anime';

  @override
  String get folderReconnect => 'Reconnect';

  @override
  String get galleryCover => 'Choose from gallery';

  @override
  String get libraryScanningFolder => 'Scanning folder...';

  @override
  String get libraryScanStopping => 'Stopping scan...';

  @override
  String get libraryFolderAdded => 'Folder added to library';

  @override
  String get libraryEmptyTitle => 'Your collection will appear here';

  @override
  String get libraryEmptyBody =>
      'Add a folder with anime — Hialyth will scan the files and create your media library. Videos stay on your computer.';

  @override
  String get libraryNoFilesTitle => 'No videos found in this folder';

  @override
  String get libraryNoFilesBody =>
      'Supported formats: .mkv, .mp4, .avi. Check the folder or run scan again.';

  @override
  String libraryNoResultsTitle(Object query) {
    return 'No results for \"$query\"';
  }

  @override
  String get libraryNoResultsBody => 'Change your query or reset filters.';

  @override
  String get libraryLoadFailed => 'Couldn’t load the library.';

  @override
  String get libraryLoading => 'Loading library…';

  @override
  String get libraryStale => 'Showing saved data. Updates failed.';

  @override
  String get networkRecommendationTitle => 'Network recommendation';

  @override
  String get networkRecommendationBody =>
      'Hialyth uses the external services AniList, Shikimori, Jikan and AniSkip to load posters, descriptions, genres, and skip timestamps.\n\nSome providers may block these services in certain regions.\n\nIf you experience errors or endless loading, enable a VPN (for example, with routing for specific IPs) or another workaround.';

  @override
  String get networkRecommendationGotIt => 'Got it';

  @override
  String detailsContinue(Object episode) {
    return 'Continue from episode $episode';
  }

  @override
  String get detailsTitleNotFound => 'Title not found';

  @override
  String detailsEpisodeNumber(Object episode) {
    return 'Episode $episode';
  }

  @override
  String get detailsEpisodesLabel => 'Episodes';

  @override
  String get detailsGenres => 'Genres';

  @override
  String get detailsMetadata => 'Metadata';

  @override
  String get detailsProgressLabel => 'Progress';

  @override
  String detailsMetadataSource(String source) {
    return 'Source: $source';
  }

  @override
  String get detailsLoadFailed => 'Couldn’t load title details.';

  @override
  String get editAnimeTitleRequired => 'Enter a title.';

  @override
  String get editAnimeSaveFailed => 'Could not save the changes. Try again.';

  @override
  String get editAnimeImagePickerFailed =>
      'Could not open the image picker. Try again.';

  @override
  String get mangaCoverInvalidPage => 'Enter a valid page number.';

  @override
  String get mangaCoverNoPages => 'This chapter has no pages.';

  @override
  String get mangaCoverSaveFailed =>
      'Could not save the cover change. Try again.';

  @override
  String get detailsOpenFolderFailed =>
      'Could not open the folder. Make sure a file manager is available and try again.';

  @override
  String get detailsCollection => 'Collection';

  @override
  String get detailsAddToCollection => 'Add to collection';

  @override
  String get detailsInformation => 'Information';

  @override
  String get detailsAdded => 'Added:';

  @override
  String get detailsWatchedLabel => 'Watched:';

  @override
  String get detailsWatchTime => 'Watch time:';

  @override
  String get detailsFolderLabel => 'Folder:';

  @override
  String get detailsTitleField => 'Title';

  @override
  String get detailsPosterUrl => 'Poster URL';

  @override
  String get detailsNewCollection => 'New collection';

  @override
  String get detailsCollectionNameHint => 'Collection name';

  @override
  String get detailsChooseCollection => 'Existing collections';

  @override
  String get detailsChooseImage => 'Select from computer';

  @override
  String detailsSyncingMetadata(Object title) {
    return 'Looking up data for \"$title\"...';
  }

  @override
  String get detailsMetadataUpdated => 'Data updated successfully!';

  @override
  String detailsMetadataNoData(String source) {
    return 'Unable to find data on $source';
  }

  @override
  String get detailsSearchMetadata => 'Search metadata';

  @override
  String get detailsShikimoriNoData => 'Unable to find data on Shikimori';

  @override
  String detailsHours(Object hours) {
    return '~$hours hours';
  }

  @override
  String get detailsMoreOptions => 'More options';

  @override
  String get detailsOptions => 'Options';

  @override
  String get detailsOpenFolderInManager => 'Open folder in file manager';

  @override
  String get detailsReplay => 'Replay';

  @override
  String get commonUnknown => 'Unknown';

  @override
  String get dialogAdd => 'Add';

  @override
  String get dialogCreate => 'Create';

  @override
  String get detailsPlayFromStart => 'Start from episode 1';

  @override
  String get detailsRewatch => 'Rewatch';

  @override
  String get detailsStatus => 'Status';

  @override
  String detailsEpisodes(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count episodes',
      one: '1 episode',
    );
    return '$_temp0';
  }

  @override
  String get detailsFormat => 'Format';

  @override
  String get detailsFolder => 'Folder';

  @override
  String get detailsDescription => 'Description';

  @override
  String get detailsReadMore => 'Read more';

  @override
  String get detailsNoDescription => 'No description available yet';

  @override
  String get detailsUpdateFromNetwork => 'Update from network';

  @override
  String detailsWatched(num total, num watched) {
    String _temp0 = intl.Intl.pluralLogic(
      watched,
      locale: localeName,
      other: '$watched watched',
      one: '1 watched',
    );
    String _temp1 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total episodes',
      one: '1 episode',
    );
    return '$_temp0 of $_temp1';
  }

  @override
  String get detailsNoEpisodes => 'No episodes found in this folder';

  @override
  String get detailsOpenFolder => 'Open folder';

  @override
  String get detailsScanAgain => 'Scan again';

  @override
  String get detailsMissingFile => 'File missing';

  @override
  String get detailsFileAccessDenied => 'File access denied';

  @override
  String get detailsFileUnavailable => 'File temporarily unavailable';

  @override
  String get detailsMarkWatched => 'Mark as watched';

  @override
  String get detailsMarkUnwatched => 'Mark as unwatched';

  @override
  String get detailsOpenFileLocation => 'Open file location';

  @override
  String get detailsRemoveFromLibrary => 'Remove from library';

  @override
  String detailsRemoveConfirmTitle(Object title) {
    return 'Remove \"$title\" from library?';
  }

  @override
  String get detailsRemoveConfirmBody =>
      'This removes the title from Hialyth. Video files on your computer are not deleted.';

  @override
  String get detailsMarkAllWatched => 'Mark all as watched';

  @override
  String get detailsEditPoster => 'Edit poster';

  @override
  String get detailsEditTitle => 'Edit title';

  @override
  String get detailsStatistics => 'Statistics';

  @override
  String get playerLoading => 'Loading...';

  @override
  String get playerNextEpisodePrompt => 'Next episode starts in...';

  @override
  String get playerMenu => 'Menu';

  @override
  String get playerEpisodes => 'Episodes';

  @override
  String get playerNotes => 'Notes';

  @override
  String get playerPlaylistEmpty => 'Playlist is empty';

  @override
  String playerEpisodeNumber(Object episode) {
    return 'Episode $episode';
  }

  @override
  String get playerVideoRequiredForNotes => 'Select a video to add notes';

  @override
  String get playerAddNoteHint => 'Add a note to the current frame...';

  @override
  String get playerNoNotes => 'No notes for this episode yet';

  @override
  String get playerNoTracks => 'No tracks available';

  @override
  String get playerTrackAuto => 'Auto';

  @override
  String get playerTrackOff => 'Off';

  @override
  String get playerTrackDetails => 'Track details';

  @override
  String playerTrackDetailsFor(String name) {
    return 'Details for $name';
  }

  @override
  String get playerTrackEmbedded => 'Embedded';

  @override
  String get playerTrackExternal => 'External';

  @override
  String get playerTrackOriginal => 'Original';

  @override
  String get playerTrackDub => 'Dub';

  @override
  String get playerTrackMvo => 'Multi-voice translation';

  @override
  String get playerTrackDvo => 'Two-voice translation';

  @override
  String get playerTrackVo => 'Voice-over';

  @override
  String get playerTrackCommentary => 'Commentary';

  @override
  String get playerTrackDescription => 'Audio description';

  @override
  String get playerTrackFull => 'Full subtitles';

  @override
  String get playerTrackSigns => 'Signs & songs';

  @override
  String get playerTrackForced => 'Forced';

  @override
  String get playerTrackSdh => 'SDH';

  @override
  String get playerTrackKaraoke => 'Karaoke';

  @override
  String get playerTrackDefault => 'Default';

  @override
  String get playerTrackUncertain => 'Uncertain';

  @override
  String get playerTrackMultiple => 'Multiple languages';

  @override
  String get playerTrackStudio => 'Studio';

  @override
  String get playerTrackRole => 'Type';

  @override
  String get playerTrackLanguage => 'Language';

  @override
  String get playerTrackLabels => 'Labels';

  @override
  String get playerTrackTitle => 'Original title';

  @override
  String get playerTrackFile => 'File name';

  @override
  String get playerTrackRawLanguage => 'Language tag';

  @override
  String get playerTrackWrong => 'Wrong result?';

  @override
  String get feedbackStart => 'Report a parsing error';

  @override
  String get feedbackMissing => 'Check a specific file';

  @override
  String get feedbackPrivacy =>
      'One example only. Nothing is saved or sent automatically.';

  @override
  String get feedbackIssue => 'What went wrong?';

  @override
  String get feedbackSelection => 'Track selection';

  @override
  String get feedbackTitle => 'Title';

  @override
  String get feedbackSeason => 'Season';

  @override
  String get feedbackEpisode => 'Episode';

  @override
  String get feedbackGrouping => 'Series grouping';

  @override
  String get feedbackObserved => 'Local result';

  @override
  String get feedbackExpected => 'Expected result';

  @override
  String get feedbackExpectedLanguage =>
      'Expected language (e.g. English or ja)';

  @override
  String get feedbackExpectedGroup => 'Expected series title';

  @override
  String get feedbackExpectedFile => 'Expected filename with extension';

  @override
  String get feedbackCheck => 'Check in this episode’s folder';

  @override
  String get feedbackNoFile =>
      'No track of this type was found with that name.';

  @override
  String get feedbackDuplicate =>
      'Several files have this name. A single match couldn’t be confirmed.';

  @override
  String get feedbackUnmatched =>
      'The file was found but didn’t match this episode.';

  @override
  String get feedbackAttached =>
      'The player already lists this file as attached.';

  @override
  String get feedbackNotAttached =>
      'The file matched this episode, but the player didn’t attach it.';

  @override
  String get feedbackUnknown => 'Unknown';

  @override
  String get feedbackPrevious => 'A · Before your change';

  @override
  String get feedbackPlaying => 'A · Player choice';

  @override
  String get feedbackIntended => 'B · Expected track';

  @override
  String get feedbackReason => 'Based on';

  @override
  String get feedbackNoEvidence => 'No matching clues';

  @override
  String get feedbackConflict => 'Conflicting clues';

  @override
  String get feedbackNearby => 'Nearby episode names';

  @override
  String get feedbackCheckReason => 'Matching rule';

  @override
  String get feedbackExpectedVisible =>
      'I expected this file to appear in the track list.';

  @override
  String get feedbackNames => 'Optional names';

  @override
  String get feedbackNamesHint =>
      'The example includes the result, rule details and your correction. Names are optional. Remove personal details before sharing.';

  @override
  String get feedbackVideo => 'Video filename';

  @override
  String get feedbackTrackFile => 'Track filename';

  @override
  String get feedbackUnsafe =>
      'Use a short name without paths, links, IDs or contact details.';

  @override
  String get feedbackInvalid =>
      'Check your correction and any included names. Use a known language, a number up to five digits, or a short name as appropriate.';

  @override
  String get feedbackPreview => 'Preview JSON';

  @override
  String get feedbackReview =>
      'Review this exact text before copying or sharing. You can go back and edit it.';

  @override
  String get feedbackCopy => 'Copy JSON';

  @override
  String get feedbackShare => 'Share JSON';

  @override
  String get feedbackCopied => 'Copied to clipboard.';

  @override
  String get feedbackExportFailed =>
      'Couldn’t open sharing or copy the example. Try again.';

  @override
  String get playerTrackCompare =>
      'Compare the original names and select the track you want.';

  @override
  String get playerTrackShowOriginal => 'Show original names';

  @override
  String get playerTrackShowParsed => 'Show parsed labels';

  @override
  String get playerTrackMissing => 'Missing a track?';

  @override
  String get playerTrackCheckAudio => 'Check external audio';

  @override
  String get playerTrackCheckSubs => 'Check external subtitles';

  @override
  String get playerTrackChecking => 'Checking local files…';

  @override
  String playerTrackCheckSummary(int files, int matched, int attached) {
    return 'Files found: $files · Matched: $matched · Attached: $attached';
  }

  @override
  String get playerTrackUnavailable =>
      'Couldn’t check this folder. Make sure the player can read the episode and its track folders.';

  @override
  String get playerTrackNoFiles =>
      'No supported files of this type were found. Check the file extension and the folder next to the episode.';

  @override
  String get playerTrackNoMatch =>
      'No file matched this episode. Check that the series, season and episode numbers agree with the video.';

  @override
  String get playerTrackAmbiguous =>
      'Some files couldn’t be linked to this episode with confidence. Check that their names match the video.';

  @override
  String get playerTrackNotAttached =>
      'Some matching files didn’t load. Check that they’re readable and contain a playable track, then reopen the episode.';

  @override
  String get playerTrackAvailable =>
      'The matching files appear to be loaded. Compare the original names in the track list to find yours.';

  @override
  String playerTrackFallback(int number) {
    return 'Track $number';
  }

  @override
  String get playerNotesScopeHint =>
      'Notes are saved at the current moment of this episode.';

  @override
  String playerNotesAtTime(String time) {
    return 'Note at $time';
  }

  @override
  String get playerSaveNote => 'Save note';

  @override
  String get playerDeleteNote => 'Delete note';

  @override
  String get playerNoteSaveFailed =>
      'Note was not saved. Your text is still here.';

  @override
  String get playerNoteDeleteFailed => 'Note was not deleted. Try again.';

  @override
  String get playerBack => 'Back';

  @override
  String get playerSpeedNormal => 'Normal';

  @override
  String get playerDubsSubs => 'Dubs & Subs';

  @override
  String get playerReturnToPlayer => 'Return to player';

  @override
  String playerResumeFrom(Object time) {
    return 'Resumed from $time';
  }

  @override
  String get playerStartOver => 'Start over';

  @override
  String playerNextEpisodeIn(Object seconds) {
    return 'Next episode in ${seconds}s';
  }

  @override
  String get playerWatchNow => 'Watch now';

  @override
  String get playerCancel => 'Cancel';

  @override
  String get playerNextEpisode => 'Next episode';

  @override
  String get playerPreviousEpisode => 'Previous episode';

  @override
  String get playerEpisodeComplete => 'Episode complete';

  @override
  String get playerSeriesComplete => 'You\'ve watched the last episode';

  @override
  String get playerReturnToTitle => 'Return to title';

  @override
  String get playerRewatchSeries => 'Rewatch series';

  @override
  String get playerPlayPause => 'Play/Pause';

  @override
  String get playerMute => 'Mute';

  @override
  String get playerVolume => 'Volume';

  @override
  String get playerSpeed => 'Speed';

  @override
  String get playerAudioTracks => 'Audio';

  @override
  String get playerSubtitleTracks => 'Subtitles';

  @override
  String get playerPictureInPicture => 'Picture in Picture';

  @override
  String get playerEpisodesNotes => 'Episodes & Notes';

  @override
  String get playerFullscreen => 'Fullscreen';

  @override
  String get playerSeekBackward => 'Seek backward 5s';

  @override
  String get playerSeekForward => 'Seek forward 5s';

  @override
  String get playerSkipOpening => 'Skip opening';

  @override
  String get playerSkipEnding => 'Skip ending';

  @override
  String get playerErrorFileNotFound => 'File not found';

  @override
  String playerErrorFileNotFoundBody(Object path) {
    return 'The video file could not be found:\n$path\n\nIt may have been moved or deleted.';
  }

  @override
  String get playerErrorFileNotFoundReturn => 'Return';

  @override
  String get playerErrorFileNotFoundDelete => 'Remove from library';

  @override
  String get playerErrorDecode => 'Playback error';

  @override
  String playerErrorDecodeBody(Object error) {
    return 'Failed to open the video file.\n$error';
  }

  @override
  String get playerErrorDecodeRetry => 'Retry';

  @override
  String get playerErrorDecodeSettings => 'Decoder settings';

  @override
  String get playerErrorDecodeBack => 'Back';

  @override
  String get playerNoAudioTrack => 'No audio track';

  @override
  String get playerNoSubtitles => 'Subtitles unavailable';

  @override
  String get playerProgressSaveFailed => 'Failed to save progress';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsAppearance => 'Appearance';

  @override
  String get settingsPlayback => 'Playback';

  @override
  String get settingsLibrary => 'Library';

  @override
  String get settingsIntegrations => 'Integrations';

  @override
  String get settingsAdvanced => 'Advanced';

  @override
  String get settingsTheme => 'Theme';

  @override
  String get settingsThemeColors => 'Theme & Colors';

  @override
  String get settingsThemePreset => 'Theme preset';

  @override
  String get settingsThemePresetClassic => 'Classic dark';

  @override
  String get settingsThemePresetNamidaDark => 'Namida dark';

  @override
  String get settingsThemePresetLinenDark => 'Linen dark';

  @override
  String get settingsThemePresetLinenLight => 'Linen light';

  @override
  String get settingsReduceTransparencyDescription =>
      'Use opaque player controls for clarity and lower rendering cost.';

  @override
  String get settingsAppAccentColor => 'App Accent Color';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsAccentColor => 'Accent color';

  @override
  String get settingsCustomColor => 'Custom color';

  @override
  String get settingsReducedTransparency => 'Reduce transparency';

  @override
  String get settingsReducedMotion => 'Reduce motion';

  @override
  String get settingsInterfaceDensity => 'Interface density';

  @override
  String get settingsDensityComfortable => 'Comfortable';

  @override
  String get settingsDensityCompact => 'Compact';

  @override
  String get settingsAutoSkip => 'Auto-skip opening/ending';

  @override
  String get settingsAutoSkipDescription =>
      'Automatically skip if AniSkip finds timestamps';

  @override
  String get settingsLanguagePriority => 'Languages (Priority)';

  @override
  String get settingsAudioJapaneseOriginal => 'Japanese (Original)';

  @override
  String get settingsAudioEnglishDub => 'English (Dub)';

  @override
  String get settingsLanguageEnglish => 'English';

  @override
  String get settingsLanguageRussian => 'Russian';

  @override
  String get settingsVideoDecoder => 'Video Decoder';

  @override
  String get settingsHardwareAccelerationDescription =>
      'Decoder changes apply when the player is reopened.';

  @override
  String get settingsDecoderAuto => 'Auto';

  @override
  String get settingsDecoderAutoSafe => 'Auto (Safe)';

  @override
  String get settingsDecoderWindowsD3d11va => 'Windows (d3d11va)';

  @override
  String get settingsDecoderDisabledCpu => 'Disabled (CPU)';

  @override
  String get settingsAutoplayNext => 'Autoplay next episode';

  @override
  String get settingsResumePlayback => 'Resume playback';

  @override
  String get settingsAudioPriority => 'Audio language priority';

  @override
  String get settingsSubtitlePriority => 'Subtitle language priority';

  @override
  String get settingsHardwareAcceleration => 'Hardware acceleration';

  @override
  String get settingsDecoder => 'Decoder';

  @override
  String get settingsDiscordRpc => 'Discord Rich Presence';

  @override
  String get settingsDiscordRpcDescription =>
      'Show the anime you are watching in your Discord status';

  @override
  String get settingsDiscordRpcEnabled => 'Enable Discord Rich Presence';

  @override
  String get settingsShikimoriStatus => 'Shikimori status';

  @override
  String get settingsAniskipStatus => 'AniSkip status';

  @override
  String get settingsCheckConnection => 'Check connection';

  @override
  String get settingsConnectionNote =>
      'Services may be unavailable in some regions without VPN.';

  @override
  String get settingsFolders => 'Library folders';

  @override
  String get settingsNoFolders => 'No folders added yet';

  @override
  String get settingsFolderQueued => 'Folder added to scan queue';

  @override
  String get settingsAddNewFolder => 'Add New Folder';

  @override
  String get settingsScanStarted => 'Scan started...';

  @override
  String get settingsScanCompleted => 'Scan completed!';

  @override
  String get settingsRescanLibrary => 'Rescan Library';

  @override
  String get settingsAddFolder => 'Add folder';

  @override
  String get settingsScanNow => 'Scan now';

  @override
  String get settingsRemoveFolder => 'Remove from sources';

  @override
  String get settingsDirectAccessSection => 'Storage access';

  @override
  String get settingsDirectAccessRestore => 'Restore all files access';

  @override
  String get settingsDirectAccessRestoreDescription =>
      'Android revoked all files access for saved folders that use direct access. Restore it to scan and play them again without adding them again.';

  @override
  String get settingsDirectAccessRestored =>
      'All files access restored. Rescan folders to refresh the library.';

  @override
  String get settingsDirectAccessFailed =>
      'Couldn’t restore all files access. Try again.';

  @override
  String get directAccessDialogTitle => 'Allow all files access?';

  @override
  String get directAccessDialogBody =>
      'Let Hialyth read your selected folders directly for faster scans and external subtitles and audio playback. Android grants access to all files, but Hialyth only scans and plays folders you add. You can stay with system folder access instead.';

  @override
  String get directAccessOpenSettings => 'Open settings';

  @override
  String get directAccessStayWithSystem => 'Stay with system access';

  @override
  String settingsLastScan(Object time) {
    return 'Last scan: $time';
  }

  @override
  String settingsTitlesCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titles',
      one: '1 title',
    );
    return '$_temp0';
  }

  @override
  String get settingsClearImageCache => 'Clear image cache';

  @override
  String get settingsClearDatabase => 'Clear database';

  @override
  String get settingsDangerZone => 'Danger Zone';

  @override
  String get settingsClearDatabaseDescription =>
      'Removes all titles, watch history, and notes. Media files on disk will NOT be deleted.';

  @override
  String get settingsClearDatabaseConfirmTitle => 'Clear database?';

  @override
  String get settingsClearDatabaseConfirmBody =>
      'This will delete all titles, progress, notes, and collections from Hialyth. Video files on your computer are NOT deleted.';

  @override
  String get settingsClearDatabaseButton => 'Clear database';

  @override
  String get settingsLogsFolder => 'Open logs folder';

  @override
  String settingsCacheSize(Object size) {
    return 'Cache size: $size';
  }

  @override
  String settingsDatabaseSize(Object size) {
    return 'Database size: $size';
  }

  @override
  String get settingsVersion => 'Version';

  @override
  String get settingsCommit => 'Commit';

  @override
  String get settingsPlatform => 'Platform';

  @override
  String get dialogCancel => 'Cancel';

  @override
  String get dialogConfirm => 'Confirm';

  @override
  String get dialogDelete => 'Delete';

  @override
  String get dialogRemove => 'Remove';

  @override
  String get dialogHide => 'Hide';

  @override
  String get dialogSave => 'Save';

  @override
  String get settingsApply => 'Apply';

  @override
  String get dialogEdit => 'Edit';

  @override
  String get dialogClose => 'Close';

  @override
  String get dialogOk => 'OK';

  @override
  String get dialogRetry => 'Retry';

  @override
  String get toastCopied => 'Copied';

  @override
  String get toastAddedToCollection => 'Added to collection';

  @override
  String get toastRemovedFromCollection => 'Removed from collection';

  @override
  String get statusPlanned => 'Planned';

  @override
  String get statusWatching => 'Watching';

  @override
  String get statusReading => 'Reading';

  @override
  String get mangaReadingStatus => 'Reading status';

  @override
  String get mangaTotalPages => 'Total pages';

  @override
  String get mangaLastRead => 'Last read';

  @override
  String get metadataFetchOption => 'Fetch automatically';

  @override
  String get metadataManualOption => 'Search manually';

  @override
  String get metadataFetchOptionHint =>
      'Use the linked entry or look for an exact match.';

  @override
  String get statusCompleted => 'Completed';

  @override
  String get statusDropped => 'Dropped';

  @override
  String timeShort(Object minutes, Object seconds) {
    return '$minutes:$seconds';
  }

  @override
  String timeLong(Object hours, Object minutes, Object seconds) {
    return '$hours:$minutes:$seconds';
  }

  @override
  String fileSizeBytes(Object bytes) {
    return '$bytes B';
  }

  @override
  String fileSizeKb(Object kb) {
    return '$kb KB';
  }

  @override
  String fileSizeMb(Object mb) {
    return '$mb MB';
  }

  @override
  String fileSizeGb(Object gb) {
    return '$gb GB';
  }

  @override
  String get settingsAccessibility => 'Accessibility';

  @override
  String get settingsReduceMotionDescription =>
      'Use instant transitions and remove decorative motion.';

  @override
  String libraryTitleCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titles',
      one: '1 title',
    );
    return '$_temp0';
  }

  @override
  String get libraryClearSearch => 'Clear search';

  @override
  String get libraryResetFilters => 'Reset filters';

  @override
  String get libraryFilterGenres => 'Filter by genre';

  @override
  String libraryFilterGenresActive(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count genre filters active',
      one: '1 genre filter active',
    );
    return '$_temp0';
  }

  @override
  String get genreFilterTitle => 'Filter by genre';

  @override
  String get genreFilterNoGenres => 'No genres';

  @override
  String get genreFilterClear => 'Clear';

  @override
  String genreFilterMixedSources(String sources) {
    return 'Genres in this library come from more than one source ($sources). Labels are shown exactly as saved and may differ.';
  }

  @override
  String get libraryNavigation => 'Library navigation';

  @override
  String get libraryBrowse => 'Your local anime collection';

  @override
  String get libraryScanError =>
      'Unable to scan the folder. Check access and try again.';

  @override
  String get scanPartial => 'Scan incomplete. Imported titles are kept.';

  @override
  String get scanPartialDenied =>
      'Scan incomplete. Reconnect folders with denied access.';

  @override
  String get scanPartialWrite => 'Titles imported. Couldn’t save the folder.';

  @override
  String get scanAccessDenied =>
      'Folder access denied. Select the folder again to reconnect.';

  @override
  String get scanMissing => 'Folder not found. Check its location.';

  @override
  String get scanUnavailable =>
      'Folder temporarily unavailable. Try again later.';

  @override
  String get scanTimedOut => 'The folder took too long to respond.';

  @override
  String get scanWriteFailed =>
      'Couldn’t save scan changes. Check storage and retry.';

  @override
  String scanSkippedItem(String name) {
    return 'Skipped: $name';
  }

  @override
  String get libraryMetadataWarning =>
      'Local files imported. Some online metadata could not be loaded.';

  @override
  String get commonSaveFailed =>
      'Unable to save. Check the title for duplicates and try again.';

  @override
  String get commonRetry => 'Try again';

  @override
  String get playerLoadFailed => 'Unable to open this video';

  @override
  String get playerLoadFailedBody =>
      'Check that the file is available and can be decoded, then try again.';

  @override
  String get playerMissingBody =>
      'The file was not found in the selected folder. Check that it still exists, then try again.';

  @override
  String get playerAccessDeniedBody =>
      'Storage access was denied. Choose another file or check access to this folder.';

  @override
  String get playerUnavailableTitle => 'Video temporarily unavailable';

  @override
  String get playerUnavailableBody =>
      'Storage did not respond. Your saved progress is kept. Try again.';

  @override
  String get playerIncompleteTitle => 'Could not verify this video';

  @override
  String get playerIncompleteBody =>
      'Storage returned incomplete details. Try again.';

  @override
  String get startupFailed => 'Unable to start the application';

  @override
  String get startupFailedBody => 'Try again to resume from this step.';

  @override
  String get startupWaiting => 'Starting the application';

  @override
  String get startupWaitingBody =>
      'This step is still running. If it stays here, close and reopen the app.';

  @override
  String get startupMedia => 'Starting the media engine';

  @override
  String get startupSettings => 'Loading settings';

  @override
  String get startupStorage => 'Accessing local storage';

  @override
  String get startupAnime => 'Opening the anime library';

  @override
  String get startupManga => 'Opening the manga library';

  @override
  String get startupApplication => 'Setting up the application';

  @override
  String get librarySort => 'Sort library';

  @override
  String get librarySortTitle => 'Title A–Z';

  @override
  String get librarySortAdded => 'Recently added';

  @override
  String get librarySortWatched => 'Last watched';

  @override
  String get librarySortProgress => 'Watch progress';

  @override
  String get libraryGrid => 'Grid view';

  @override
  String get libraryList => 'List view';

  @override
  String get libraryContinueWatching => 'Continue watching';

  @override
  String libraryResumePoint(int episode, String time) {
    return 'Ep. $episode · $time';
  }

  @override
  String get detailsReadLess => 'Show less';

  @override
  String detailsSavedPosition(Object time) {
    return 'Resume at $time';
  }

  @override
  String get settingsClearConfirmation => 'Type DELETE to confirm';

  @override
  String get settingsViewLogs => 'View application logs';

  @override
  String get settingsDiagnostics => 'Diagnostics';

  @override
  String get settingsRawLogWarning =>
      'Raw logs can contain private details. Use a diagnostic report to share safely.';

  @override
  String get settingsCreateReport => 'Create diagnostic report';

  @override
  String get settingsCreateReportHint =>
      'Review a filtered ZIP before choosing where to share it.';

  @override
  String get diagnosticTitle => 'Diagnostic report';

  @override
  String get diagnosticPrivacy =>
      'Includes the app version, device model, Android version, selected settings, library counts and recent events. Excludes media names, paths, notes, raw messages and stack traces.';

  @override
  String get diagnosticPreview => 'Review files';

  @override
  String diagnosticSummary(int count, int size) {
    return '$count events · $size KB';
  }

  @override
  String get diagnosticPrevious => 'Include previous session';

  @override
  String get diagnosticUnavailable =>
      'Previous session unavailable. Only this session is included.';

  @override
  String get diagnosticScope =>
      'Up to 200 recent events per session. Nothing is sent automatically.';

  @override
  String get diagnosticPartial =>
      'Some report details are unavailable. Review the files before sharing.';

  @override
  String get diagnosticStartup =>
      'Includes recent events and available app and device details. Library counts and settings are omitted.';

  @override
  String get diagnosticShareTimeout =>
      'Sharing took too long. Check whether the Android chooser opened before trying again.';

  @override
  String get diagnosticShare => 'Share ZIP';

  @override
  String get diagnosticAdvice =>
      'Choose a trusted recipient. Include what you did, what you expected and what happened in your message.';

  @override
  String get diagnosticCreateFailed =>
      'Could not prepare the report. Try again.';

  @override
  String get diagnosticShareFailed =>
      'Could not open sharing. Check your available storage and try again.';

  @override
  String get diagnosticEmpty => 'No events recorded.';

  @override
  String get commonOperationFailed =>
      'The operation could not be completed. Try again.';

  @override
  String get libraryScanCancelled =>
      'Scan cancelled. Already imported files are kept.';

  @override
  String get readerPreviewTitle => 'Manga reader preview';

  @override
  String get readerPreviewDescription =>
      'Try reading modes and gestures on test pages.';

  @override
  String get readerReadingMode => 'Reading mode';

  @override
  String get readerModeRtl => 'Right to left (manga)';

  @override
  String get readerModeLtr => 'Left to right';

  @override
  String get readerModeVertical => 'Vertical pages';

  @override
  String get readerModeStrip => 'Webtoon';

  @override
  String get readerModeStripGaps => 'Webtoon with gaps';

  @override
  String get readerGoToPage => 'Go to page';

  @override
  String get readerNextPage => 'Next page';

  @override
  String get readerPreviousPage => 'Previous page';

  @override
  String readerSamplePage(int page) {
    return 'Test page $page';
  }

  @override
  String readerPageOf(int page, int total) {
    return '$page / $total';
  }

  @override
  String get libraryMediaSwitchLabel => 'Switch library media';

  @override
  String get libraryMediaAnime => 'Anime';

  @override
  String get libraryMediaManga => 'Manga';

  @override
  String get librarySearch => 'Search';

  @override
  String get libraryDrawerBrowse => 'Browse';

  @override
  String get libraryDrawerStatus => 'Status';

  @override
  String get mangaLibraryTitle => 'Manga library';

  @override
  String mangaTitleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count manga',
      one: '1 manga',
    );
    return '$_temp0';
  }

  @override
  String get mangaEmptyTitle => 'Your manga library is empty';

  @override
  String get mangaEmptyBody =>
      'Add a folder with chapter images or .cbz/.cbr/.rar archives. Files stay on your device.';

  @override
  String get mangaAddFolder => 'Add manga folder';

  @override
  String get mangaFolders => 'Manga folders';

  @override
  String get mangaRescan => 'Rescan manga';

  @override
  String get mangaRemoveFolder => 'Remove folder';

  @override
  String get mangaRemoveFolderTitle => 'Remove manga folder?';

  @override
  String get mangaRemoveFolderBody =>
      'Scanned manga from this folder will be removed from Hialyth. Files on disk are not deleted.';

  @override
  String get mangaScanning => 'Scanning manga...';

  @override
  String get mangaScanFailed =>
      'Unable to scan the manga folder. Check access and try again.';

  @override
  String get mangaFolderAdded => 'Manga folder added';

  @override
  String get mangaNoMangaFound => 'No manga found in this folder';

  @override
  String mangaScanWarnings(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count warnings during scan',
      one: '1 warning during scan',
    );
    return '$_temp0';
  }

  @override
  String mangaContinueProgress(int chapter, int page) {
    return 'Continue: Ch. $chapter · p. $page';
  }

  @override
  String get mangaNotStarted => 'Not started';

  @override
  String mangaDetailsPosition(int chapter, int page) {
    return 'Ch. $chapter · p. $page';
  }

  @override
  String get mangaChooseChapter => 'Choose chapter';

  @override
  String get mangaChapterSheetTitle => 'Chapters';

  @override
  String mangaChapterNumber(int number) {
    return 'Chapter $number';
  }

  @override
  String mangaReaderChapterPosition(int chapter, int count) {
    return 'Chapter $chapter of $count';
  }

  @override
  String mangaChapterPageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$_temp0';
  }

  @override
  String mangaCoverSemantics(String title) {
    return 'Cover for $title';
  }

  @override
  String get mangaSetCover => 'Set cover';

  @override
  String get mangaResetCover => 'Reset cover';

  @override
  String get mangaCoverPage => 'Page number';

  @override
  String get mangaCoverError => 'Could not load this cover';

  @override
  String get mangaCoverLoading => 'Loading cover';

  @override
  String get mangaCoverMissing => 'No cover';

  @override
  String get mangaCoverUnavailable => 'Cover unavailable';

  @override
  String get mangaCoverFocus => 'Spread crop';

  @override
  String get mangaCoverFocusHint => 'Used for two-page spread covers';

  @override
  String get mangaCoverFocusLeft => 'Left';

  @override
  String get mangaCoverFocusCenter => 'Center';

  @override
  String get mangaCoverFocusRight => 'Right';

  @override
  String get mangaReaderImageError => 'Page failed to load';

  @override
  String get mangaReaderPageTooLarge =>
      'This page is too large to open safely.';

  @override
  String get mangaReaderEntryCorrupt =>
      'The page in this archive is damaged. Repair or replace the archive, then retry.';

  @override
  String get mangaReaderPageEmpty => 'This page contains no image data.';

  @override
  String get mangaReaderEmptyChapter => 'This chapter has no pages.';

  @override
  String get mangaReaderLoadFailed => 'Couldn’t open manga';

  @override
  String get mangaReaderLoadFailedBody =>
      'Couldn’t load the chapters or reading position. Try again.';

  @override
  String get mangaReaderUnavailable => 'Manga unavailable';

  @override
  String get mangaReaderUnavailableBody =>
      'This manga is no longer in the library. Check the folder and rescan it.';

  @override
  String get mangaProgressSaveFailed =>
      'Couldn’t save your reading position. Try again before leaving.';

  @override
  String get mangaCompletionFailed =>
      'Couldn’t mark this manga as finished. Try again.';

  @override
  String get mangaCompletionMirrorFailed =>
      'Marked as finished. Couldn’t update your reading position in settings.';

  @override
  String get mangaCompletionReloadFailed =>
      'Marked as finished. Couldn’t reload the manga.';

  @override
  String get mangaReaderLoading => 'Loading page...';

  @override
  String get mangaReaderRetry => 'Retry';

  @override
  String mangaReaderPageSemantics(int page) {
    return 'Page $page';
  }

  @override
  String get mangaNextChapter => 'Next chapter';

  @override
  String get mangaFinishManga => 'Finish';

  @override
  String get mangaProgressUnavailable => 'Position unavailable';

  @override
  String get mangaProgressUnavailableBody =>
      'The saved chapter is no longer available. Choose a chapter to continue reading; the saved position is kept until then.';

  @override
  String get mangaProgressCorrupt => 'Saved position could not be read';

  @override
  String get mangaProgressCorruptBody =>
      'The saved reading position was preserved in quarantine so it is not overwritten silently. Choose a chapter to continue reading.';

  @override
  String get mangaRestorePartial =>
      'Removed from ignored items, but the folder could not be rescanned. Try scanning again.';

  @override
  String get mangaMergedPartial =>
      'The titles were merged, but some duplicate details could not be cleaned up.';

  @override
  String get mangaChapterNoticeClose => 'Got it';

  @override
  String get settingsMangaIndexing => 'Indexing';

  @override
  String get settingsMangaIndexingDescription =>
      'Manga duplicate handling and ignored titles';

  @override
  String get mangaCollapseDownloadCopiesTitle =>
      'Collapse identical download copies';

  @override
  String get mangaCollapseDownloadCopiesDescription =>
      'Show files such as Volume 1.cbz and Volume 1 (1).cbz together when all pages match. Separate from auto-merge; applies on the next scan. On by default.';

  @override
  String get mangaAutoMergeTitle => 'Auto-merge duplicate manga';

  @override
  String get mangaAutoMergeDescription =>
      'Combine identical chapters or volumes into one assembled unit. Off by default.';

  @override
  String get mangaIgnoredTitle => 'Ignored items';

  @override
  String get mangaIgnoredEmpty => 'No ignored manga or chapters.';

  @override
  String get mangaIgnoredSeriesLabel => 'Series';

  @override
  String get mangaIgnoredChapterLabel => 'Chapter / volume';

  @override
  String get mangaIgnoredNote =>
      'Ignored items are skipped on rescans. Files on disk are untouched.';

  @override
  String get mangaRestore => 'Restore';

  @override
  String get mangaRestored => 'Restored. Rescan started.';

  @override
  String get mangaDuplicateBadge => 'Duplicate';

  @override
  String get mangaDuplicateHintTitle => 'Duplicates can be handled';

  @override
  String get mangaDuplicateHintBody =>
      'Identical chapters or volumes were found. Merge them into one unit or hide an extra copy from a card or chapter menu.';

  @override
  String get mangaDuplicateHintDismiss => 'Got it';

  @override
  String get mangaDuplicateActions => 'Duplicate actions';

  @override
  String get mangaMergeDuplicates => 'Merge duplicates';

  @override
  String get mangaHideExtraCopy => 'Hide extra copy';

  @override
  String mangaMergedBadge(int count) {
    return 'Merged · $count sources';
  }

  @override
  String get mangaRemoveFromLibrary => 'Remove from library';

  @override
  String get mangaDetailsRemoveShort => 'Remove';

  @override
  String mangaRemoveTitleConfirmTitle(String title) {
    return 'Remove \"$title\" from library?';
  }

  @override
  String get mangaRemoveTitleConfirmBody =>
      'This title will be ignored on rescans and its record, cached cover and progress will be removed. Files on disk are not deleted. Restore it from Settings → Indexing.';

  @override
  String mangaRemoveChapterConfirmTitle(String chapter) {
    return 'Remove \"$chapter\" from library?';
  }

  @override
  String get mangaRemoveChapterConfirmBody =>
      'This chapter or source will be ignored on rescans and removed from the record. Files on disk are not deleted. Restore it from Settings → Indexing.';

  @override
  String mangaRemoveAssembledChapterConfirmBody(int count) {
    return 'This assembled chapter and its $count sources will be ignored on rescans and removed from the record. Files on disk are not deleted. Restore them from Settings → Indexing.';
  }

  @override
  String mangaHideChapterConfirmTitle(String chapter) {
    return 'Hide \"$chapter\"?';
  }

  @override
  String get mangaHideChapterConfirmBody =>
      'This extra copy will be ignored on rescans and removed from the record. Files on disk are not deleted. Restore it from Settings → Indexing.';

  @override
  String get mangaChaptersButton => 'Chapters';

  @override
  String get mangaChapterActions => 'Chapter actions';

  @override
  String get mangaChapterPrevious => 'Previous chapter';

  @override
  String get mangaChapterNext => 'Next chapter';

  @override
  String get mangaChapterCurrent => 'Current';

  @override
  String mangaChapterProgressPage(int page) {
    return 'Saved page $page';
  }

  @override
  String get mangaDetailsTitle => 'Manga details';

  @override
  String get mangaDetailsAction => 'Details';

  @override
  String get mangaReadContinue => 'Continue reading';

  @override
  String get mangaReadStart => 'Start reading';

  @override
  String get mangaDetailsDescription => 'Description';

  @override
  String get mangaDetailsAlternativeTitles => 'Alternative titles';

  @override
  String get mangaDetailsAuthor => 'Author';

  @override
  String get mangaDetailsStatus => 'Status';

  @override
  String get mangaDetailsYear => 'Year';

  @override
  String metadataSearchTitle(String source) {
    return 'Search $source';
  }

  @override
  String get metadataSourceLabel => 'Source';

  @override
  String get metadataAnimeSearchHint => 'Anime title';

  @override
  String get mangaMetadataSearchHint => 'Manga title';

  @override
  String get metadataSourceOverrideHint =>
      'Not your default source. Genres and matches may differ.';

  @override
  String metadataNoResults(String source) {
    return 'Nothing found on $source';
  }

  @override
  String get metadataSearchAction => 'Search';

  @override
  String get metadataUpdated => 'Metadata updated';

  @override
  String get metadataFailed => 'Unable to fetch metadata';

  @override
  String get metadataEmpty => 'No matches found.';

  @override
  String get metadataAmbiguous =>
      'No unique match. Use manual search to choose a title.';

  @override
  String get metadataOffline =>
      'Cannot reach the source. Check your connection and try again.';

  @override
  String get metadataTimeout => 'The lookup timed out. Try again later.';

  @override
  String get metadataRateLimited =>
      'The source limits requests. Try again later.';

  @override
  String metadataRetryAfter(int seconds) {
    return 'Request limit reached. Try again in $seconds s.';
  }

  @override
  String get metadataRemoteFailure =>
      'The source could not complete the request. Try again later.';

  @override
  String get metadataInvalidResponse => 'The source returned invalid data.';

  @override
  String get metadataWriteRejected =>
      'Could not save metadata. Check the title and retry.';

  @override
  String get metadataCoverUnavailable =>
      'Metadata saved. The cover could not be updated.';

  @override
  String get metadataConflictsUnknown =>
      'Could not check the library. Existing titles may use other sources. Keep their saved metadata and switch the default for new lookups?';

  @override
  String libraryUnclassified(int count) {
    return 'Files with no usable title: $count.';
  }

  @override
  String metadataSearchOptionHint(String source) {
    return 'Pick a match from $source results';
  }

  @override
  String metadataDetailsNone(String source) {
    return 'No metadata yet. Lookup uses $source and works offline once cached.';
  }

  @override
  String get settingsMetadataSources => 'Metadata sources';

  @override
  String get settingsAnimeMetadataSource => 'Anime source';

  @override
  String get settingsMangaMetadataSource => 'Manga source';

  @override
  String get settingsMetadataSourcesNote =>
      'Genres come directly from each site and are not translated. Mixing sources can reduce genre filter consistency.';

  @override
  String metadataSourceSwitchTitle(String kind) {
    return 'Switch $kind metadata source?';
  }

  @override
  String metadataSourceSwitchBody(int count, String source) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titles keep their current metadata sources.',
      one: '1 title keeps its current metadata source.',
    );
    return '$_temp0 New lookups use $source. Existing titles are not refreshed automatically; genres and descriptions may differ between sites (for example, Экшен vs Action).';
  }

  @override
  String get metadataSourceSwitchConfirm => 'Switch';

  @override
  String get bulkRefreshAnimeTitle => 'Refresh anime metadata';

  @override
  String get bulkRefreshMangaTitle => 'Refresh manga metadata';

  @override
  String get bulkRefreshSubtitle => 'Refresh titles with the active source';

  @override
  String bulkRefreshUsesSource(String source) {
    return 'Uses $source. Matching happens one title at a time; ambiguous titles stay unchanged for manual search.';
  }

  @override
  String get bulkRefreshModeMissingMetadata => 'Missing metadata only';

  @override
  String get bulkRefreshModeMissingMetadataDescription =>
      'Titles without saved metadata';

  @override
  String get bulkRefreshModeMissingGenres => 'Missing genres only';

  @override
  String get bulkRefreshModeMissingGenresDescription =>
      'Titles that have metadata but no genres';

  @override
  String get bulkRefreshModeAll => 'All titles from the active source';

  @override
  String bulkRefreshModeAllDescription(String source) {
    return 'Re-fetch every title using $source';
  }

  @override
  String get bulkRefreshStart => 'Start';

  @override
  String get bulkRefreshCancel => 'Cancel refresh';

  @override
  String bulkRefreshRunning(int processed, int total) {
    return 'Refreshing $processed of $total';
  }

  @override
  String get bulkRefreshCompleteTitle => 'Metadata refresh complete';

  @override
  String get bulkRefreshCancelledTitle => 'Metadata refresh cancelled';

  @override
  String bulkRefreshReportUpdated(int count) {
    return 'Updated: $count';
  }

  @override
  String bulkRefreshReportSkipped(int count) {
    return 'Skipped: $count';
  }

  @override
  String bulkRefreshReportAmbiguous(int count) {
    return 'Left unchanged (ambiguous): $count';
  }

  @override
  String bulkRefreshReportFailed(int count) {
    return 'Failed: $count';
  }

  @override
  String get bulkRefreshError => 'Unable to start metadata refresh';

  @override
  String get bulkRefreshReadFailed =>
      'Couldn’t read the library. Check storage access and try again.';

  @override
  String get bulkRefreshStoppedTitle => 'Metadata refresh stopped';

  @override
  String get bulkRefreshStoppedBody =>
      'Couldn’t finish metadata refresh. Try again.';

  @override
  String bulkRefreshStoppedAt(int processed, int total) {
    return 'Stopped after $processed of $total';
  }

  @override
  String get bulkRefreshRetryRemaining =>
      'Retry uses the original source for failed and unfinished titles only.';

  @override
  String get bulkRefreshPartialTitle => 'Some titles couldn’t be updated';

  @override
  String mangaDetailsMetadataSource(String source, String date) {
    return 'Source: $source · Updated $date';
  }

  @override
  String get mangaDetailsMetadataNone =>
      'No metadata yet. Lookup uses Shikimori and works offline once cached.';

  @override
  String get mangaMetadataSearchOptionHint =>
      'Pick a match from Shikimori results';

  @override
  String get mangaMetadataSearchTitle => 'Search Shikimori';

  @override
  String get mangaMetadataSearchAction => 'Search';

  @override
  String get mangaMetadataNoResults => 'Nothing found on Shikimori';

  @override
  String get mangaMetadataUpdated => 'Metadata updated';

  @override
  String get mangaMetadataFailed => 'Unable to fetch metadata';

  @override
  String get mangaDetailsDuplicates => 'Duplicates';

  @override
  String mangaDetailsChapterCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chapters',
      one: '1 chapter',
    );
    return '$_temp0';
  }

  @override
  String get settingsClearCacheTitle => 'Clear cached files';

  @override
  String get settingsClearCacheDescription =>
      'Removes generated covers, metadata images, and temporary archive copies. Library, settings, and media files on disk are kept.';

  @override
  String get settingsClearCacheConfirmTitle => 'Clear cached files?';

  @override
  String get settingsClearCacheConfirmBody =>
      'Cached covers and temporary archive copies will be rebuilt when needed. Your library, settings, and media files are not deleted.';

  @override
  String get settingsClearCacheButton => 'Clear cache';

  @override
  String get settingsAnimeLibraryTitle => 'Remove anime library';

  @override
  String get settingsAnimeLibraryDescription =>
      'Removes indexed anime titles, watch progress, notes, and collections from Hialyth. Folders, settings, and video files on disk are kept.';

  @override
  String get settingsAnimeLibraryConfirmTitle => 'Remove anime library?';

  @override
  String get settingsAnimeLibraryConfirmBody =>
      'This deletes all anime titles, progress, notes, and collections from Hialyth. Video files on disk are NOT deleted.';

  @override
  String get settingsMangaLibraryTitle => 'Remove manga library';

  @override
  String get settingsMangaLibraryDescription =>
      'Removes indexed manga titles, reading progress, merge decisions, and ignore metadata from Hialyth. Folders, settings, and manga files on disk are kept.';

  @override
  String get settingsMangaLibraryConfirmTitle => 'Remove manga library?';

  @override
  String get settingsMangaLibraryConfirmBody =>
      'This deletes all indexed manga titles, reading progress, merge decisions, and ignore entries from Hialyth. Manga files on disk are NOT deleted.';

  @override
  String get settingsResetSettingsSection => 'Reset settings';

  @override
  String get settingsResetAppearance => 'Reset appearance settings';

  @override
  String get settingsResetPlayback => 'Reset playback settings';

  @override
  String get settingsResetLibrary => 'Reset library settings';

  @override
  String get settingsResetReader => 'Reset reader settings';

  @override
  String get settingsResetIntegrations => 'Reset integration settings';

  @override
  String get settingsResetAllSettings => 'Reset all settings';

  @override
  String get settingsCategoryResetDescription =>
      'Restores defaults for this category only. Other settings and library data are kept.';

  @override
  String get settingsCategoryResetConfirmBody =>
      'Defaults for this settings category will be restored. Other categories and your library are kept.';

  @override
  String get settingsResetButton => 'Reset';

  @override
  String get settingsResetAllSettingsDescription =>
      'Restores all app settings to defaults. Indexed library titles and saved progress are kept; library folders are cleared.';

  @override
  String get settingsResetAllSettingsConfirmBody =>
      'All appearance, playback, library, reader, and integration settings return to defaults. Indexed titles and progress are kept; library folders are cleared.';

  @override
  String settingsResetPartialBody(String done, String remaining) {
    return 'Completed: $done. Remaining: $remaining. Try again to finish only the remaining steps.';
  }

  @override
  String get settingsResetStepNone => 'None';

  @override
  String get settingsResetStepAnimeLibrary => 'Anime library';

  @override
  String get settingsResetStepAnimePreferences => 'Anime preferences';

  @override
  String get settingsResetStepMangaLibrary => 'Manga library';

  @override
  String get settingsResetStepMangaPreferences => 'Manga preferences';

  @override
  String get settingsResetStepPreferences => 'Preferences';

  @override
  String get settingsResetStepSettings => 'Settings';

  @override
  String get settingsResetStepCovers => 'Cached covers';

  @override
  String get settingsResetStepArchiveCache => 'Archive cache';

  @override
  String get settingsResetStepImageCache => 'Image cache';

  @override
  String get settingsFullResetTitle => 'Reset app data';

  @override
  String get settingsFullResetDescription =>
      'Removes both libraries, saved progress, cached files, and all settings from Hialyth. Media files on disk are NOT deleted.';

  @override
  String get settingsFullResetConfirmTitle => 'Reset all app data?';

  @override
  String get settingsFullResetConfirmBody =>
      'This deletes both libraries, progress, caches, and every preference from Hialyth. Your media files on disk are NOT deleted.';

  @override
  String get settingsFullResetButton => 'Reset app data';
}
