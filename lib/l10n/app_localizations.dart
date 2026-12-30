import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Hialyth'**
  String get appTitle;

  /// No description provided for @libraryTitle.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get libraryTitle;

  /// No description provided for @libraryAllTitles.
  ///
  /// In en, this message translates to:
  /// **'All titles'**
  String get libraryAllTitles;

  /// No description provided for @libraryWatching.
  ///
  /// In en, this message translates to:
  /// **'Watching'**
  String get libraryWatching;

  /// No description provided for @libraryPlanned.
  ///
  /// In en, this message translates to:
  /// **'Planned'**
  String get libraryPlanned;

  /// No description provided for @libraryCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get libraryCompleted;

  /// No description provided for @libraryDropped.
  ///
  /// In en, this message translates to:
  /// **'Dropped'**
  String get libraryDropped;

  /// No description provided for @libraryCollections.
  ///
  /// In en, this message translates to:
  /// **'My collections'**
  String get libraryCollections;

  /// No description provided for @librarySettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get librarySettings;

  /// No description provided for @libraryModeTooltip.
  ///
  /// In en, this message translates to:
  /// **'Mode: Anime\n(Click to switch)'**
  String get libraryModeTooltip;

  /// No description provided for @librarySearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search...'**
  String get librarySearchHint;

  /// No description provided for @libraryNoCollections.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have any collections yet'**
  String get libraryNoCollections;

  /// No description provided for @libraryNothingFound.
  ///
  /// In en, this message translates to:
  /// **'Nothing found'**
  String get libraryNothingFound;

  /// No description provided for @libraryAddFolder.
  ///
  /// In en, this message translates to:
  /// **'Add folder'**
  String get libraryAddFolder;

  /// No description provided for @animeFolders.
  ///
  /// In en, this message translates to:
  /// **'Anime folders'**
  String get animeFolders;

  /// No description provided for @animeRescan.
  ///
  /// In en, this message translates to:
  /// **'Rescan Anime'**
  String get animeRescan;

  /// No description provided for @folderReconnect.
  ///
  /// In en, this message translates to:
  /// **'Reconnect'**
  String get folderReconnect;

  /// No description provided for @galleryCover.
  ///
  /// In en, this message translates to:
  /// **'Choose from gallery'**
  String get galleryCover;

  /// No description provided for @libraryScanningFolder.
  ///
  /// In en, this message translates to:
  /// **'Scanning folder...'**
  String get libraryScanningFolder;

  /// No description provided for @libraryScanStopping.
  ///
  /// In en, this message translates to:
  /// **'Stopping scan...'**
  String get libraryScanStopping;

  /// No description provided for @libraryFolderAdded.
  ///
  /// In en, this message translates to:
  /// **'Folder added to library'**
  String get libraryFolderAdded;

  /// No description provided for @libraryEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Your collection will appear here'**
  String get libraryEmptyTitle;

  /// No description provided for @libraryEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Add a folder with anime — Hialyth will scan the files and create your media library. Videos stay on your computer.'**
  String get libraryEmptyBody;

  /// No description provided for @libraryNoFilesTitle.
  ///
  /// In en, this message translates to:
  /// **'No videos found in this folder'**
  String get libraryNoFilesTitle;

  /// No description provided for @libraryNoFilesBody.
  ///
  /// In en, this message translates to:
  /// **'Supported formats: .mkv, .mp4, .avi. Check the folder or run scan again.'**
  String get libraryNoFilesBody;

  /// No description provided for @libraryNoResultsTitle.
  ///
  /// In en, this message translates to:
  /// **'No results for \"{query}\"'**
  String libraryNoResultsTitle(Object query);

  /// No description provided for @libraryNoResultsBody.
  ///
  /// In en, this message translates to:
  /// **'Change your query or reset filters.'**
  String get libraryNoResultsBody;

  /// No description provided for @libraryLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load the library.'**
  String get libraryLoadFailed;

  /// No description provided for @libraryLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading library…'**
  String get libraryLoading;

  /// No description provided for @libraryStale.
  ///
  /// In en, this message translates to:
  /// **'Showing saved data. Updates failed.'**
  String get libraryStale;

  /// No description provided for @networkRecommendationTitle.
  ///
  /// In en, this message translates to:
  /// **'Network recommendation'**
  String get networkRecommendationTitle;

  /// No description provided for @networkRecommendationBody.
  ///
  /// In en, this message translates to:
  /// **'Hialyth uses the external services AniList, Shikimori, Jikan and AniSkip to load posters, descriptions, genres, and skip timestamps.\n\nSome providers may block these services in certain regions.\n\nIf you experience errors or endless loading, enable a VPN (for example, with routing for specific IPs) or another workaround.'**
  String get networkRecommendationBody;

  /// No description provided for @networkRecommendationGotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get networkRecommendationGotIt;

  /// No description provided for @detailsContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue from episode {episode}'**
  String detailsContinue(Object episode);

  /// No description provided for @detailsTitleNotFound.
  ///
  /// In en, this message translates to:
  /// **'Title not found'**
  String get detailsTitleNotFound;

  /// No description provided for @detailsEpisodeNumber.
  ///
  /// In en, this message translates to:
  /// **'Episode {episode}'**
  String detailsEpisodeNumber(Object episode);

  /// No description provided for @detailsEpisodesLabel.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get detailsEpisodesLabel;

  /// No description provided for @detailsGenres.
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get detailsGenres;

  /// No description provided for @detailsMetadata.
  ///
  /// In en, this message translates to:
  /// **'Metadata'**
  String get detailsMetadata;

  /// No description provided for @detailsProgressLabel.
  ///
  /// In en, this message translates to:
  /// **'Progress'**
  String get detailsProgressLabel;

  /// No description provided for @detailsMetadataSource.
  ///
  /// In en, this message translates to:
  /// **'Source: {source}'**
  String detailsMetadataSource(String source);

  /// No description provided for @detailsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load title details.'**
  String get detailsLoadFailed;

  /// No description provided for @editAnimeTitleRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a title.'**
  String get editAnimeTitleRequired;

  /// No description provided for @editAnimeSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the changes. Try again.'**
  String get editAnimeSaveFailed;

  /// No description provided for @editAnimeImagePickerFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the image picker. Try again.'**
  String get editAnimeImagePickerFailed;

  /// No description provided for @mangaCoverInvalidPage.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid page number.'**
  String get mangaCoverInvalidPage;

  /// No description provided for @mangaCoverNoPages.
  ///
  /// In en, this message translates to:
  /// **'This chapter has no pages.'**
  String get mangaCoverNoPages;

  /// No description provided for @mangaCoverSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the cover change. Try again.'**
  String get mangaCoverSaveFailed;

  /// No description provided for @detailsOpenFolderFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the folder. Make sure a file manager is available and try again.'**
  String get detailsOpenFolderFailed;

  /// No description provided for @detailsCollection.
  ///
  /// In en, this message translates to:
  /// **'Collection'**
  String get detailsCollection;

  /// No description provided for @detailsAddToCollection.
  ///
  /// In en, this message translates to:
  /// **'Add to collection'**
  String get detailsAddToCollection;

  /// No description provided for @detailsInformation.
  ///
  /// In en, this message translates to:
  /// **'Information'**
  String get detailsInformation;

  /// No description provided for @detailsAdded.
  ///
  /// In en, this message translates to:
  /// **'Added:'**
  String get detailsAdded;

  /// No description provided for @detailsWatchedLabel.
  ///
  /// In en, this message translates to:
  /// **'Watched:'**
  String get detailsWatchedLabel;

  /// No description provided for @detailsWatchTime.
  ///
  /// In en, this message translates to:
  /// **'Watch time:'**
  String get detailsWatchTime;

  /// No description provided for @detailsFolderLabel.
  ///
  /// In en, this message translates to:
  /// **'Folder:'**
  String get detailsFolderLabel;

  /// No description provided for @detailsTitleField.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get detailsTitleField;

  /// No description provided for @detailsPosterUrl.
  ///
  /// In en, this message translates to:
  /// **'Poster URL'**
  String get detailsPosterUrl;

  /// No description provided for @detailsNewCollection.
  ///
  /// In en, this message translates to:
  /// **'New collection'**
  String get detailsNewCollection;

  /// No description provided for @detailsCollectionNameHint.
  ///
  /// In en, this message translates to:
  /// **'Collection name'**
  String get detailsCollectionNameHint;

  /// No description provided for @detailsChooseCollection.
  ///
  /// In en, this message translates to:
  /// **'Existing collections'**
  String get detailsChooseCollection;

  /// No description provided for @detailsChooseImage.
  ///
  /// In en, this message translates to:
  /// **'Select from computer'**
  String get detailsChooseImage;

  /// No description provided for @detailsSyncingMetadata.
  ///
  /// In en, this message translates to:
  /// **'Looking up data for \"{title}\"...'**
  String detailsSyncingMetadata(Object title);

  /// No description provided for @detailsMetadataUpdated.
  ///
  /// In en, this message translates to:
  /// **'Data updated successfully!'**
  String get detailsMetadataUpdated;

  /// No description provided for @detailsMetadataNoData.
  ///
  /// In en, this message translates to:
  /// **'Unable to find data on {source}'**
  String detailsMetadataNoData(String source);

  /// No description provided for @detailsSearchMetadata.
  ///
  /// In en, this message translates to:
  /// **'Search metadata'**
  String get detailsSearchMetadata;

  /// No description provided for @detailsShikimoriNoData.
  ///
  /// In en, this message translates to:
  /// **'Unable to find data on Shikimori'**
  String get detailsShikimoriNoData;

  /// No description provided for @detailsHours.
  ///
  /// In en, this message translates to:
  /// **'~{hours} hours'**
  String detailsHours(Object hours);

  /// No description provided for @detailsMoreOptions.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get detailsMoreOptions;

  /// No description provided for @detailsOptions.
  ///
  /// In en, this message translates to:
  /// **'Options'**
  String get detailsOptions;

  /// No description provided for @detailsOpenFolderInManager.
  ///
  /// In en, this message translates to:
  /// **'Open folder in file manager'**
  String get detailsOpenFolderInManager;

  /// No description provided for @detailsReplay.
  ///
  /// In en, this message translates to:
  /// **'Replay'**
  String get detailsReplay;

  /// No description provided for @commonUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get commonUnknown;

  /// No description provided for @dialogAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get dialogAdd;

  /// No description provided for @dialogCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get dialogCreate;

  /// No description provided for @detailsPlayFromStart.
  ///
  /// In en, this message translates to:
  /// **'Start from episode 1'**
  String get detailsPlayFromStart;

  /// No description provided for @detailsRewatch.
  ///
  /// In en, this message translates to:
  /// **'Rewatch'**
  String get detailsRewatch;

  /// No description provided for @detailsStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get detailsStatus;

  /// No description provided for @detailsEpisodes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 episode} other{{count} episodes}}'**
  String detailsEpisodes(num count);

  /// No description provided for @detailsFormat.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get detailsFormat;

  /// No description provided for @detailsFolder.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get detailsFolder;

  /// No description provided for @detailsDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get detailsDescription;

  /// No description provided for @detailsReadMore.
  ///
  /// In en, this message translates to:
  /// **'Read more'**
  String get detailsReadMore;

  /// No description provided for @detailsNoDescription.
  ///
  /// In en, this message translates to:
  /// **'No description available yet'**
  String get detailsNoDescription;

  /// No description provided for @detailsUpdateFromNetwork.
  ///
  /// In en, this message translates to:
  /// **'Update from network'**
  String get detailsUpdateFromNetwork;

  /// No description provided for @detailsWatched.
  ///
  /// In en, this message translates to:
  /// **'{watched, plural, =1{1 watched} other{{watched} watched}} of {total, plural, =1{1 episode} other{{total} episodes}}'**
  String detailsWatched(num total, num watched);

  /// No description provided for @detailsNoEpisodes.
  ///
  /// In en, this message translates to:
  /// **'No episodes found in this folder'**
  String get detailsNoEpisodes;

  /// No description provided for @detailsOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Open folder'**
  String get detailsOpenFolder;

  /// No description provided for @detailsScanAgain.
  ///
  /// In en, this message translates to:
  /// **'Scan again'**
  String get detailsScanAgain;

  /// No description provided for @detailsMissingFile.
  ///
  /// In en, this message translates to:
  /// **'File missing'**
  String get detailsMissingFile;

  /// No description provided for @detailsFileAccessDenied.
  ///
  /// In en, this message translates to:
  /// **'File access denied'**
  String get detailsFileAccessDenied;

  /// No description provided for @detailsFileUnavailable.
  ///
  /// In en, this message translates to:
  /// **'File temporarily unavailable'**
  String get detailsFileUnavailable;

  /// No description provided for @detailsMarkWatched.
  ///
  /// In en, this message translates to:
  /// **'Mark as watched'**
  String get detailsMarkWatched;

  /// No description provided for @detailsMarkUnwatched.
  ///
  /// In en, this message translates to:
  /// **'Mark as unwatched'**
  String get detailsMarkUnwatched;

  /// No description provided for @detailsOpenFileLocation.
  ///
  /// In en, this message translates to:
  /// **'Open file location'**
  String get detailsOpenFileLocation;

  /// No description provided for @detailsRemoveFromLibrary.
  ///
  /// In en, this message translates to:
  /// **'Remove from library'**
  String get detailsRemoveFromLibrary;

  /// No description provided for @detailsRemoveConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove \"{title}\" from library?'**
  String detailsRemoveConfirmTitle(Object title);

  /// No description provided for @detailsRemoveConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This removes the title from Hialyth. Video files on your computer are not deleted.'**
  String get detailsRemoveConfirmBody;

  /// No description provided for @detailsMarkAllWatched.
  ///
  /// In en, this message translates to:
  /// **'Mark all as watched'**
  String get detailsMarkAllWatched;

  /// No description provided for @detailsEditPoster.
  ///
  /// In en, this message translates to:
  /// **'Edit poster'**
  String get detailsEditPoster;

  /// No description provided for @detailsEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit title'**
  String get detailsEditTitle;

  /// No description provided for @detailsStatistics.
  ///
  /// In en, this message translates to:
  /// **'Statistics'**
  String get detailsStatistics;

  /// No description provided for @playerLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading...'**
  String get playerLoading;

  /// No description provided for @playerNextEpisodePrompt.
  ///
  /// In en, this message translates to:
  /// **'Next episode starts in...'**
  String get playerNextEpisodePrompt;

  /// No description provided for @playerMenu.
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get playerMenu;

  /// No description provided for @playerEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get playerEpisodes;

  /// No description provided for @playerNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get playerNotes;

  /// No description provided for @playerPlaylistEmpty.
  ///
  /// In en, this message translates to:
  /// **'Playlist is empty'**
  String get playerPlaylistEmpty;

  /// No description provided for @playerEpisodeNumber.
  ///
  /// In en, this message translates to:
  /// **'Episode {episode}'**
  String playerEpisodeNumber(Object episode);

  /// No description provided for @playerVideoRequiredForNotes.
  ///
  /// In en, this message translates to:
  /// **'Select a video to add notes'**
  String get playerVideoRequiredForNotes;

  /// No description provided for @playerAddNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Add a note to the current frame...'**
  String get playerAddNoteHint;

  /// No description provided for @playerNoNotes.
  ///
  /// In en, this message translates to:
  /// **'No notes for this episode yet'**
  String get playerNoNotes;

  /// No description provided for @playerNoTracks.
  ///
  /// In en, this message translates to:
  /// **'No tracks available'**
  String get playerNoTracks;

  /// No description provided for @playerTrackAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get playerTrackAuto;

  /// No description provided for @playerTrackOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get playerTrackOff;

  /// No description provided for @playerTrackDetails.
  ///
  /// In en, this message translates to:
  /// **'Track details'**
  String get playerTrackDetails;

  /// No description provided for @playerTrackDetailsFor.
  ///
  /// In en, this message translates to:
  /// **'Details for {name}'**
  String playerTrackDetailsFor(String name);

  /// No description provided for @playerTrackEmbedded.
  ///
  /// In en, this message translates to:
  /// **'Embedded'**
  String get playerTrackEmbedded;

  /// No description provided for @playerTrackExternal.
  ///
  /// In en, this message translates to:
  /// **'External'**
  String get playerTrackExternal;

  /// No description provided for @playerTrackOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get playerTrackOriginal;

  /// No description provided for @playerTrackDub.
  ///
  /// In en, this message translates to:
  /// **'Dub'**
  String get playerTrackDub;

  /// No description provided for @playerTrackMvo.
  ///
  /// In en, this message translates to:
  /// **'Multi-voice translation'**
  String get playerTrackMvo;

  /// No description provided for @playerTrackDvo.
  ///
  /// In en, this message translates to:
  /// **'Two-voice translation'**
  String get playerTrackDvo;

  /// No description provided for @playerTrackVo.
  ///
  /// In en, this message translates to:
  /// **'Voice-over'**
  String get playerTrackVo;

  /// No description provided for @playerTrackCommentary.
  ///
  /// In en, this message translates to:
  /// **'Commentary'**
  String get playerTrackCommentary;

  /// No description provided for @playerTrackDescription.
  ///
  /// In en, this message translates to:
  /// **'Audio description'**
  String get playerTrackDescription;

  /// No description provided for @playerTrackFull.
  ///
  /// In en, this message translates to:
  /// **'Full subtitles'**
  String get playerTrackFull;

  /// No description provided for @playerTrackSigns.
  ///
  /// In en, this message translates to:
  /// **'Signs & songs'**
  String get playerTrackSigns;

  /// No description provided for @playerTrackForced.
  ///
  /// In en, this message translates to:
  /// **'Forced'**
  String get playerTrackForced;

  /// No description provided for @playerTrackSdh.
  ///
  /// In en, this message translates to:
  /// **'SDH'**
  String get playerTrackSdh;

  /// No description provided for @playerTrackKaraoke.
  ///
  /// In en, this message translates to:
  /// **'Karaoke'**
  String get playerTrackKaraoke;

  /// No description provided for @playerTrackDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get playerTrackDefault;

  /// No description provided for @playerTrackUncertain.
  ///
  /// In en, this message translates to:
  /// **'Uncertain'**
  String get playerTrackUncertain;

  /// No description provided for @playerTrackMultiple.
  ///
  /// In en, this message translates to:
  /// **'Multiple languages'**
  String get playerTrackMultiple;

  /// No description provided for @playerTrackStudio.
  ///
  /// In en, this message translates to:
  /// **'Studio'**
  String get playerTrackStudio;

  /// No description provided for @playerTrackRole.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get playerTrackRole;

  /// No description provided for @playerTrackLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get playerTrackLanguage;

  /// No description provided for @playerTrackLabels.
  ///
  /// In en, this message translates to:
  /// **'Labels'**
  String get playerTrackLabels;

  /// No description provided for @playerTrackTitle.
  ///
  /// In en, this message translates to:
  /// **'Original title'**
  String get playerTrackTitle;

  /// No description provided for @playerTrackFile.
  ///
  /// In en, this message translates to:
  /// **'File name'**
  String get playerTrackFile;

  /// No description provided for @playerTrackRawLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language tag'**
  String get playerTrackRawLanguage;

  /// No description provided for @playerTrackWrong.
  ///
  /// In en, this message translates to:
  /// **'Wrong result?'**
  String get playerTrackWrong;

  /// No description provided for @feedbackStart.
  ///
  /// In en, this message translates to:
  /// **'Report a parsing error'**
  String get feedbackStart;

  /// No description provided for @feedbackMissing.
  ///
  /// In en, this message translates to:
  /// **'Check a specific file'**
  String get feedbackMissing;

  /// No description provided for @feedbackPrivacy.
  ///
  /// In en, this message translates to:
  /// **'One example only. Nothing is saved or sent automatically.'**
  String get feedbackPrivacy;

  /// No description provided for @feedbackIssue.
  ///
  /// In en, this message translates to:
  /// **'What went wrong?'**
  String get feedbackIssue;

  /// No description provided for @feedbackSelection.
  ///
  /// In en, this message translates to:
  /// **'Track selection'**
  String get feedbackSelection;

  /// No description provided for @feedbackTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get feedbackTitle;

  /// No description provided for @feedbackSeason.
  ///
  /// In en, this message translates to:
  /// **'Season'**
  String get feedbackSeason;

  /// No description provided for @feedbackEpisode.
  ///
  /// In en, this message translates to:
  /// **'Episode'**
  String get feedbackEpisode;

  /// No description provided for @feedbackGrouping.
  ///
  /// In en, this message translates to:
  /// **'Series grouping'**
  String get feedbackGrouping;

  /// No description provided for @feedbackObserved.
  ///
  /// In en, this message translates to:
  /// **'Local result'**
  String get feedbackObserved;

  /// No description provided for @feedbackExpected.
  ///
  /// In en, this message translates to:
  /// **'Expected result'**
  String get feedbackExpected;

  /// No description provided for @feedbackExpectedLanguage.
  ///
  /// In en, this message translates to:
  /// **'Expected language (e.g. English or ja)'**
  String get feedbackExpectedLanguage;

  /// No description provided for @feedbackExpectedGroup.
  ///
  /// In en, this message translates to:
  /// **'Expected series title'**
  String get feedbackExpectedGroup;

  /// No description provided for @feedbackExpectedFile.
  ///
  /// In en, this message translates to:
  /// **'Expected filename with extension'**
  String get feedbackExpectedFile;

  /// No description provided for @feedbackCheck.
  ///
  /// In en, this message translates to:
  /// **'Check in this episode’s folder'**
  String get feedbackCheck;

  /// No description provided for @feedbackNoFile.
  ///
  /// In en, this message translates to:
  /// **'No track of this type was found with that name.'**
  String get feedbackNoFile;

  /// No description provided for @feedbackDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Several files have this name. A single match couldn’t be confirmed.'**
  String get feedbackDuplicate;

  /// No description provided for @feedbackUnmatched.
  ///
  /// In en, this message translates to:
  /// **'The file was found but didn’t match this episode.'**
  String get feedbackUnmatched;

  /// No description provided for @feedbackAttached.
  ///
  /// In en, this message translates to:
  /// **'The player already lists this file as attached.'**
  String get feedbackAttached;

  /// No description provided for @feedbackNotAttached.
  ///
  /// In en, this message translates to:
  /// **'The file matched this episode, but the player didn’t attach it.'**
  String get feedbackNotAttached;

  /// No description provided for @feedbackUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get feedbackUnknown;

  /// No description provided for @feedbackPrevious.
  ///
  /// In en, this message translates to:
  /// **'A · Before your change'**
  String get feedbackPrevious;

  /// No description provided for @feedbackPlaying.
  ///
  /// In en, this message translates to:
  /// **'A · Player choice'**
  String get feedbackPlaying;

  /// No description provided for @feedbackIntended.
  ///
  /// In en, this message translates to:
  /// **'B · Expected track'**
  String get feedbackIntended;

  /// No description provided for @feedbackReason.
  ///
  /// In en, this message translates to:
  /// **'Based on'**
  String get feedbackReason;

  /// No description provided for @feedbackNoEvidence.
  ///
  /// In en, this message translates to:
  /// **'No matching clues'**
  String get feedbackNoEvidence;

  /// No description provided for @feedbackConflict.
  ///
  /// In en, this message translates to:
  /// **'Conflicting clues'**
  String get feedbackConflict;

  /// No description provided for @feedbackNearby.
  ///
  /// In en, this message translates to:
  /// **'Nearby episode names'**
  String get feedbackNearby;

  /// No description provided for @feedbackCheckReason.
  ///
  /// In en, this message translates to:
  /// **'Matching rule'**
  String get feedbackCheckReason;

  /// No description provided for @feedbackExpectedVisible.
  ///
  /// In en, this message translates to:
  /// **'I expected this file to appear in the track list.'**
  String get feedbackExpectedVisible;

  /// No description provided for @feedbackNames.
  ///
  /// In en, this message translates to:
  /// **'Optional names'**
  String get feedbackNames;

  /// No description provided for @feedbackNamesHint.
  ///
  /// In en, this message translates to:
  /// **'The example includes the result, rule details and your correction. Names are optional. Remove personal details before sharing.'**
  String get feedbackNamesHint;

  /// No description provided for @feedbackVideo.
  ///
  /// In en, this message translates to:
  /// **'Video filename'**
  String get feedbackVideo;

  /// No description provided for @feedbackTrackFile.
  ///
  /// In en, this message translates to:
  /// **'Track filename'**
  String get feedbackTrackFile;

  /// No description provided for @feedbackUnsafe.
  ///
  /// In en, this message translates to:
  /// **'Use a short name without paths, links, IDs or contact details.'**
  String get feedbackUnsafe;

  /// No description provided for @feedbackInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check your correction and any included names. Use a known language, a number up to five digits, or a short name as appropriate.'**
  String get feedbackInvalid;

  /// No description provided for @feedbackPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview JSON'**
  String get feedbackPreview;

  /// No description provided for @feedbackReview.
  ///
  /// In en, this message translates to:
  /// **'Review this exact text before copying or sharing. You can go back and edit it.'**
  String get feedbackReview;

  /// No description provided for @feedbackCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy JSON'**
  String get feedbackCopy;

  /// No description provided for @feedbackShare.
  ///
  /// In en, this message translates to:
  /// **'Share JSON'**
  String get feedbackShare;

  /// No description provided for @feedbackCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard.'**
  String get feedbackCopied;

  /// No description provided for @feedbackExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open sharing or copy the example. Try again.'**
  String get feedbackExportFailed;

  /// No description provided for @playerTrackCompare.
  ///
  /// In en, this message translates to:
  /// **'Compare the original names and select the track you want.'**
  String get playerTrackCompare;

  /// No description provided for @playerTrackShowOriginal.
  ///
  /// In en, this message translates to:
  /// **'Show original names'**
  String get playerTrackShowOriginal;

  /// No description provided for @playerTrackShowParsed.
  ///
  /// In en, this message translates to:
  /// **'Show parsed labels'**
  String get playerTrackShowParsed;

  /// No description provided for @playerTrackMissing.
  ///
  /// In en, this message translates to:
  /// **'Missing a track?'**
  String get playerTrackMissing;

  /// No description provided for @playerTrackCheckAudio.
  ///
  /// In en, this message translates to:
  /// **'Check external audio'**
  String get playerTrackCheckAudio;

  /// No description provided for @playerTrackCheckSubs.
  ///
  /// In en, this message translates to:
  /// **'Check external subtitles'**
  String get playerTrackCheckSubs;

  /// No description provided for @playerTrackChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking local files…'**
  String get playerTrackChecking;

  /// No description provided for @playerTrackCheckSummary.
  ///
  /// In en, this message translates to:
  /// **'Files found: {files} · Matched: {matched} · Attached: {attached}'**
  String playerTrackCheckSummary(int files, int matched, int attached);

  /// No description provided for @playerTrackUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t check this folder. Make sure the player can read the episode and its track folders.'**
  String get playerTrackUnavailable;

  /// No description provided for @playerTrackNoFiles.
  ///
  /// In en, this message translates to:
  /// **'No supported files of this type were found. Check the file extension and the folder next to the episode.'**
  String get playerTrackNoFiles;

  /// No description provided for @playerTrackNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No file matched this episode. Check that the series, season and episode numbers agree with the video.'**
  String get playerTrackNoMatch;

  /// No description provided for @playerTrackAmbiguous.
  ///
  /// In en, this message translates to:
  /// **'Some files couldn’t be linked to this episode with confidence. Check that their names match the video.'**
  String get playerTrackAmbiguous;

  /// No description provided for @playerTrackNotAttached.
  ///
  /// In en, this message translates to:
  /// **'Some matching files didn’t load. Check that they’re readable and contain a playable track, then reopen the episode.'**
  String get playerTrackNotAttached;

  /// No description provided for @playerTrackAvailable.
  ///
  /// In en, this message translates to:
  /// **'The matching files appear to be loaded. Compare the original names in the track list to find yours.'**
  String get playerTrackAvailable;

  /// No description provided for @playerTrackFallback.
  ///
  /// In en, this message translates to:
  /// **'Track {number}'**
  String playerTrackFallback(int number);

  /// No description provided for @playerNotesScopeHint.
  ///
  /// In en, this message translates to:
  /// **'Notes are saved at the current moment of this episode.'**
  String get playerNotesScopeHint;

  /// No description provided for @playerNotesAtTime.
  ///
  /// In en, this message translates to:
  /// **'Note at {time}'**
  String playerNotesAtTime(String time);

  /// No description provided for @playerSaveNote.
  ///
  /// In en, this message translates to:
  /// **'Save note'**
  String get playerSaveNote;

  /// No description provided for @playerDeleteNote.
  ///
  /// In en, this message translates to:
  /// **'Delete note'**
  String get playerDeleteNote;

  /// No description provided for @playerNoteSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Note was not saved. Your text is still here.'**
  String get playerNoteSaveFailed;

  /// No description provided for @playerNoteDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Note was not deleted. Try again.'**
  String get playerNoteDeleteFailed;

  /// No description provided for @playerBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get playerBack;

  /// No description provided for @playerSpeedNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get playerSpeedNormal;

  /// No description provided for @playerDubsSubs.
  ///
  /// In en, this message translates to:
  /// **'Dubs & Subs'**
  String get playerDubsSubs;

  /// No description provided for @playerReturnToPlayer.
  ///
  /// In en, this message translates to:
  /// **'Return to player'**
  String get playerReturnToPlayer;

  /// No description provided for @playerResumeFrom.
  ///
  /// In en, this message translates to:
  /// **'Resumed from {time}'**
  String playerResumeFrom(Object time);

  /// No description provided for @playerStartOver.
  ///
  /// In en, this message translates to:
  /// **'Start over'**
  String get playerStartOver;

  /// No description provided for @playerNextEpisodeIn.
  ///
  /// In en, this message translates to:
  /// **'Next episode in {seconds}s'**
  String playerNextEpisodeIn(Object seconds);

  /// No description provided for @playerWatchNow.
  ///
  /// In en, this message translates to:
  /// **'Watch now'**
  String get playerWatchNow;

  /// No description provided for @playerCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get playerCancel;

  /// No description provided for @playerNextEpisode.
  ///
  /// In en, this message translates to:
  /// **'Next episode'**
  String get playerNextEpisode;

  /// No description provided for @playerPreviousEpisode.
  ///
  /// In en, this message translates to:
  /// **'Previous episode'**
  String get playerPreviousEpisode;

  /// No description provided for @playerEpisodeComplete.
  ///
  /// In en, this message translates to:
  /// **'Episode complete'**
  String get playerEpisodeComplete;

  /// No description provided for @playerSeriesComplete.
  ///
  /// In en, this message translates to:
  /// **'You\'ve watched the last episode'**
  String get playerSeriesComplete;

  /// No description provided for @playerReturnToTitle.
  ///
  /// In en, this message translates to:
  /// **'Return to title'**
  String get playerReturnToTitle;

  /// No description provided for @playerRewatchSeries.
  ///
  /// In en, this message translates to:
  /// **'Rewatch series'**
  String get playerRewatchSeries;

  /// No description provided for @playerPlayPause.
  ///
  /// In en, this message translates to:
  /// **'Play/Pause'**
  String get playerPlayPause;

  /// No description provided for @playerMute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get playerMute;

  /// No description provided for @playerVolume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get playerVolume;

  /// No description provided for @playerSpeed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get playerSpeed;

  /// No description provided for @playerAudioTracks.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get playerAudioTracks;

  /// No description provided for @playerSubtitleTracks.
  ///
  /// In en, this message translates to:
  /// **'Subtitles'**
  String get playerSubtitleTracks;

  /// No description provided for @playerPictureInPicture.
  ///
  /// In en, this message translates to:
  /// **'Picture in Picture'**
  String get playerPictureInPicture;

  /// No description provided for @playerEpisodesNotes.
  ///
  /// In en, this message translates to:
  /// **'Episodes & Notes'**
  String get playerEpisodesNotes;

  /// No description provided for @playerFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Fullscreen'**
  String get playerFullscreen;

  /// No description provided for @playerSeekBackward.
  ///
  /// In en, this message translates to:
  /// **'Seek backward 5s'**
  String get playerSeekBackward;

  /// No description provided for @playerSeekForward.
  ///
  /// In en, this message translates to:
  /// **'Seek forward 5s'**
  String get playerSeekForward;

  /// No description provided for @playerSkipOpening.
  ///
  /// In en, this message translates to:
  /// **'Skip opening'**
  String get playerSkipOpening;

  /// No description provided for @playerSkipEnding.
  ///
  /// In en, this message translates to:
  /// **'Skip ending'**
  String get playerSkipEnding;

  /// No description provided for @playerErrorFileNotFound.
  ///
  /// In en, this message translates to:
  /// **'File not found'**
  String get playerErrorFileNotFound;

  /// No description provided for @playerErrorFileNotFoundBody.
  ///
  /// In en, this message translates to:
  /// **'The video file could not be found:\n{path}\n\nIt may have been moved or deleted.'**
  String playerErrorFileNotFoundBody(Object path);

  /// No description provided for @playerErrorFileNotFoundReturn.
  ///
  /// In en, this message translates to:
  /// **'Return'**
  String get playerErrorFileNotFoundReturn;

  /// No description provided for @playerErrorFileNotFoundDelete.
  ///
  /// In en, this message translates to:
  /// **'Remove from library'**
  String get playerErrorFileNotFoundDelete;

  /// No description provided for @playerErrorDecode.
  ///
  /// In en, this message translates to:
  /// **'Playback error'**
  String get playerErrorDecode;

  /// No description provided for @playerErrorDecodeBody.
  ///
  /// In en, this message translates to:
  /// **'Failed to open the video file.\n{error}'**
  String playerErrorDecodeBody(Object error);

  /// No description provided for @playerErrorDecodeRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get playerErrorDecodeRetry;

  /// No description provided for @playerErrorDecodeSettings.
  ///
  /// In en, this message translates to:
  /// **'Decoder settings'**
  String get playerErrorDecodeSettings;

  /// No description provided for @playerErrorDecodeBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get playerErrorDecodeBack;

  /// No description provided for @playerNoAudioTrack.
  ///
  /// In en, this message translates to:
  /// **'No audio track'**
  String get playerNoAudioTrack;

  /// No description provided for @playerNoSubtitles.
  ///
  /// In en, this message translates to:
  /// **'Subtitles unavailable'**
  String get playerNoSubtitles;

  /// No description provided for @playerProgressSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save progress'**
  String get playerProgressSaveFailed;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// No description provided for @settingsPlayback.
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get settingsPlayback;

  /// No description provided for @settingsLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get settingsLibrary;

  /// No description provided for @settingsIntegrations.
  ///
  /// In en, this message translates to:
  /// **'Integrations'**
  String get settingsIntegrations;

  /// No description provided for @settingsAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get settingsAdvanced;

  /// No description provided for @settingsTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsTheme;

  /// No description provided for @settingsThemeColors.
  ///
  /// In en, this message translates to:
  /// **'Theme & Colors'**
  String get settingsThemeColors;

  /// No description provided for @settingsThemePreset.
  ///
  /// In en, this message translates to:
  /// **'Theme preset'**
  String get settingsThemePreset;

  /// No description provided for @settingsThemePresetClassic.
  ///
  /// In en, this message translates to:
  /// **'Classic dark'**
  String get settingsThemePresetClassic;

  /// No description provided for @settingsThemePresetNamidaDark.
  ///
  /// In en, this message translates to:
  /// **'Namida dark'**
  String get settingsThemePresetNamidaDark;

  /// No description provided for @settingsThemePresetLinenDark.
  ///
  /// In en, this message translates to:
  /// **'Linen dark'**
  String get settingsThemePresetLinenDark;

  /// No description provided for @settingsThemePresetLinenLight.
  ///
  /// In en, this message translates to:
  /// **'Linen light'**
  String get settingsThemePresetLinenLight;

  /// No description provided for @settingsReduceTransparencyDescription.
  ///
  /// In en, this message translates to:
  /// **'Use opaque player controls for clarity and lower rendering cost.'**
  String get settingsReduceTransparencyDescription;

  /// No description provided for @settingsAppAccentColor.
  ///
  /// In en, this message translates to:
  /// **'App Accent Color'**
  String get settingsAppAccentColor;

  /// No description provided for @settingsThemeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsThemeSystem;

  /// No description provided for @settingsThemeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// No description provided for @settingsThemeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// No description provided for @settingsAccentColor.
  ///
  /// In en, this message translates to:
  /// **'Accent color'**
  String get settingsAccentColor;

  /// No description provided for @settingsCustomColor.
  ///
  /// In en, this message translates to:
  /// **'Custom color'**
  String get settingsCustomColor;

  /// No description provided for @settingsReducedTransparency.
  ///
  /// In en, this message translates to:
  /// **'Reduce transparency'**
  String get settingsReducedTransparency;

  /// No description provided for @settingsReducedMotion.
  ///
  /// In en, this message translates to:
  /// **'Reduce motion'**
  String get settingsReducedMotion;

  /// No description provided for @settingsInterfaceDensity.
  ///
  /// In en, this message translates to:
  /// **'Interface density'**
  String get settingsInterfaceDensity;

  /// No description provided for @settingsDensityComfortable.
  ///
  /// In en, this message translates to:
  /// **'Comfortable'**
  String get settingsDensityComfortable;

  /// No description provided for @settingsDensityCompact.
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get settingsDensityCompact;

  /// No description provided for @settingsAutoSkip.
  ///
  /// In en, this message translates to:
  /// **'Auto-skip opening/ending'**
  String get settingsAutoSkip;

  /// No description provided for @settingsAutoSkipDescription.
  ///
  /// In en, this message translates to:
  /// **'Automatically skip if AniSkip finds timestamps'**
  String get settingsAutoSkipDescription;

  /// No description provided for @settingsLanguagePriority.
  ///
  /// In en, this message translates to:
  /// **'Languages (Priority)'**
  String get settingsLanguagePriority;

  /// No description provided for @settingsAudioJapaneseOriginal.
  ///
  /// In en, this message translates to:
  /// **'Japanese (Original)'**
  String get settingsAudioJapaneseOriginal;

  /// No description provided for @settingsAudioEnglishDub.
  ///
  /// In en, this message translates to:
  /// **'English (Dub)'**
  String get settingsAudioEnglishDub;

  /// No description provided for @settingsLanguageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get settingsLanguageEnglish;

  /// No description provided for @settingsLanguageRussian.
  ///
  /// In en, this message translates to:
  /// **'Russian'**
  String get settingsLanguageRussian;

  /// No description provided for @settingsVideoDecoder.
  ///
  /// In en, this message translates to:
  /// **'Video Decoder'**
  String get settingsVideoDecoder;

  /// No description provided for @settingsHardwareAccelerationDescription.
  ///
  /// In en, this message translates to:
  /// **'Decoder changes apply when the player is reopened.'**
  String get settingsHardwareAccelerationDescription;

  /// No description provided for @settingsDecoderAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get settingsDecoderAuto;

  /// No description provided for @settingsDecoderAutoSafe.
  ///
  /// In en, this message translates to:
  /// **'Auto (Safe)'**
  String get settingsDecoderAutoSafe;

  /// No description provided for @settingsDecoderWindowsD3d11va.
  ///
  /// In en, this message translates to:
  /// **'Windows (d3d11va)'**
  String get settingsDecoderWindowsD3d11va;

  /// No description provided for @settingsDecoderDisabledCpu.
  ///
  /// In en, this message translates to:
  /// **'Disabled (CPU)'**
  String get settingsDecoderDisabledCpu;

  /// No description provided for @settingsAutoplayNext.
  ///
  /// In en, this message translates to:
  /// **'Autoplay next episode'**
  String get settingsAutoplayNext;

  /// No description provided for @settingsResumePlayback.
  ///
  /// In en, this message translates to:
  /// **'Resume playback'**
  String get settingsResumePlayback;

  /// No description provided for @settingsAudioPriority.
  ///
  /// In en, this message translates to:
  /// **'Audio language priority'**
  String get settingsAudioPriority;

  /// No description provided for @settingsSubtitlePriority.
  ///
  /// In en, this message translates to:
  /// **'Subtitle language priority'**
  String get settingsSubtitlePriority;

  /// No description provided for @settingsHardwareAcceleration.
  ///
  /// In en, this message translates to:
  /// **'Hardware acceleration'**
  String get settingsHardwareAcceleration;

  /// No description provided for @settingsDecoder.
  ///
  /// In en, this message translates to:
  /// **'Decoder'**
  String get settingsDecoder;

  /// No description provided for @settingsDiscordRpc.
  ///
  /// In en, this message translates to:
  /// **'Discord Rich Presence'**
  String get settingsDiscordRpc;

  /// No description provided for @settingsDiscordRpcDescription.
  ///
  /// In en, this message translates to:
  /// **'Show the anime you are watching in your Discord status'**
  String get settingsDiscordRpcDescription;

  /// No description provided for @settingsDiscordRpcEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enable Discord Rich Presence'**
  String get settingsDiscordRpcEnabled;

  /// No description provided for @settingsShikimoriStatus.
  ///
  /// In en, this message translates to:
  /// **'Shikimori status'**
  String get settingsShikimoriStatus;

  /// No description provided for @settingsAniskipStatus.
  ///
  /// In en, this message translates to:
  /// **'AniSkip status'**
  String get settingsAniskipStatus;

  /// No description provided for @settingsCheckConnection.
  ///
  /// In en, this message translates to:
  /// **'Check connection'**
  String get settingsCheckConnection;

  /// No description provided for @settingsConnectionNote.
  ///
  /// In en, this message translates to:
  /// **'Services may be unavailable in some regions without VPN.'**
  String get settingsConnectionNote;

  /// No description provided for @settingsFolders.
  ///
  /// In en, this message translates to:
  /// **'Library folders'**
  String get settingsFolders;

  /// No description provided for @settingsNoFolders.
  ///
  /// In en, this message translates to:
  /// **'No folders added yet'**
  String get settingsNoFolders;

  /// No description provided for @settingsFolderQueued.
  ///
  /// In en, this message translates to:
  /// **'Folder added to scan queue'**
  String get settingsFolderQueued;

  /// No description provided for @settingsAddNewFolder.
  ///
  /// In en, this message translates to:
  /// **'Add New Folder'**
  String get settingsAddNewFolder;

  /// No description provided for @settingsScanStarted.
  ///
  /// In en, this message translates to:
  /// **'Scan started...'**
  String get settingsScanStarted;

  /// No description provided for @settingsScanCompleted.
  ///
  /// In en, this message translates to:
  /// **'Scan completed!'**
  String get settingsScanCompleted;

  /// No description provided for @settingsRescanLibrary.
  ///
  /// In en, this message translates to:
  /// **'Rescan Library'**
  String get settingsRescanLibrary;

  /// No description provided for @settingsAddFolder.
  ///
  /// In en, this message translates to:
  /// **'Add folder'**
  String get settingsAddFolder;

  /// No description provided for @settingsScanNow.
  ///
  /// In en, this message translates to:
  /// **'Scan now'**
  String get settingsScanNow;

  /// No description provided for @settingsRemoveFolder.
  ///
  /// In en, this message translates to:
  /// **'Remove from sources'**
  String get settingsRemoveFolder;

  /// No description provided for @settingsDirectAccessSection.
  ///
  /// In en, this message translates to:
  /// **'Storage access'**
  String get settingsDirectAccessSection;

  /// No description provided for @settingsDirectAccessRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore all files access'**
  String get settingsDirectAccessRestore;

  /// No description provided for @settingsDirectAccessRestoreDescription.
  ///
  /// In en, this message translates to:
  /// **'Android revoked all files access for saved folders that use direct access. Restore it to scan and play them again without adding them again.'**
  String get settingsDirectAccessRestoreDescription;

  /// No description provided for @settingsDirectAccessRestored.
  ///
  /// In en, this message translates to:
  /// **'All files access restored. Rescan folders to refresh the library.'**
  String get settingsDirectAccessRestored;

  /// No description provided for @settingsDirectAccessFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t restore all files access. Try again.'**
  String get settingsDirectAccessFailed;

  /// No description provided for @directAccessDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow all files access?'**
  String get directAccessDialogTitle;

  /// No description provided for @directAccessDialogBody.
  ///
  /// In en, this message translates to:
  /// **'Let Hialyth read your selected folders directly for faster scans and external subtitles and audio playback. Android grants access to all files, but Hialyth only scans and plays folders you add. You can stay with system folder access instead.'**
  String get directAccessDialogBody;

  /// No description provided for @directAccessOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get directAccessOpenSettings;

  /// No description provided for @directAccessStayWithSystem.
  ///
  /// In en, this message translates to:
  /// **'Stay with system access'**
  String get directAccessStayWithSystem;

  /// No description provided for @settingsLastScan.
  ///
  /// In en, this message translates to:
  /// **'Last scan: {time}'**
  String settingsLastScan(Object time);

  /// No description provided for @settingsTitlesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 title} other{{count} titles}}'**
  String settingsTitlesCount(num count);

  /// No description provided for @settingsClearImageCache.
  ///
  /// In en, this message translates to:
  /// **'Clear image cache'**
  String get settingsClearImageCache;

  /// No description provided for @settingsClearDatabase.
  ///
  /// In en, this message translates to:
  /// **'Clear database'**
  String get settingsClearDatabase;

  /// No description provided for @settingsDangerZone.
  ///
  /// In en, this message translates to:
  /// **'Danger Zone'**
  String get settingsDangerZone;

  /// No description provided for @settingsClearDatabaseDescription.
  ///
  /// In en, this message translates to:
  /// **'Removes all titles, watch history, and notes. Media files on disk will NOT be deleted.'**
  String get settingsClearDatabaseDescription;

  /// No description provided for @settingsClearDatabaseConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear database?'**
  String get settingsClearDatabaseConfirmTitle;

  /// No description provided for @settingsClearDatabaseConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This will delete all titles, progress, notes, and collections from Hialyth. Video files on your computer are NOT deleted.'**
  String get settingsClearDatabaseConfirmBody;

  /// No description provided for @settingsClearDatabaseButton.
  ///
  /// In en, this message translates to:
  /// **'Clear database'**
  String get settingsClearDatabaseButton;

  /// No description provided for @settingsLogsFolder.
  ///
  /// In en, this message translates to:
  /// **'Open logs folder'**
  String get settingsLogsFolder;

  /// No description provided for @settingsCacheSize.
  ///
  /// In en, this message translates to:
  /// **'Cache size: {size}'**
  String settingsCacheSize(Object size);

  /// No description provided for @settingsDatabaseSize.
  ///
  /// In en, this message translates to:
  /// **'Database size: {size}'**
  String settingsDatabaseSize(Object size);

  /// No description provided for @settingsVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get settingsVersion;

  /// No description provided for @settingsCommit.
  ///
  /// In en, this message translates to:
  /// **'Commit'**
  String get settingsCommit;

  /// No description provided for @settingsPlatform.
  ///
  /// In en, this message translates to:
  /// **'Platform'**
  String get settingsPlatform;

  /// No description provided for @dialogCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get dialogCancel;

  /// No description provided for @dialogConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get dialogConfirm;

  /// No description provided for @dialogDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get dialogDelete;

  /// No description provided for @dialogRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get dialogRemove;

  /// No description provided for @dialogHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get dialogHide;

  /// No description provided for @dialogSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get dialogSave;

  /// No description provided for @settingsApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get settingsApply;

  /// No description provided for @dialogEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get dialogEdit;

  /// No description provided for @dialogClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get dialogClose;

  /// No description provided for @dialogOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get dialogOk;

  /// No description provided for @dialogRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get dialogRetry;

  /// No description provided for @toastCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get toastCopied;

  /// No description provided for @toastAddedToCollection.
  ///
  /// In en, this message translates to:
  /// **'Added to collection'**
  String get toastAddedToCollection;

  /// No description provided for @toastRemovedFromCollection.
  ///
  /// In en, this message translates to:
  /// **'Removed from collection'**
  String get toastRemovedFromCollection;

  /// No description provided for @statusPlanned.
  ///
  /// In en, this message translates to:
  /// **'Planned'**
  String get statusPlanned;

  /// No description provided for @statusWatching.
  ///
  /// In en, this message translates to:
  /// **'Watching'**
  String get statusWatching;

  /// No description provided for @statusReading.
  ///
  /// In en, this message translates to:
  /// **'Reading'**
  String get statusReading;

  /// No description provided for @mangaReadingStatus.
  ///
  /// In en, this message translates to:
  /// **'Reading status'**
  String get mangaReadingStatus;

  /// No description provided for @mangaTotalPages.
  ///
  /// In en, this message translates to:
  /// **'Total pages'**
  String get mangaTotalPages;

  /// No description provided for @mangaLastRead.
  ///
  /// In en, this message translates to:
  /// **'Last read'**
  String get mangaLastRead;

  /// No description provided for @metadataFetchOption.
  ///
  /// In en, this message translates to:
  /// **'Fetch automatically'**
  String get metadataFetchOption;

  /// No description provided for @metadataManualOption.
  ///
  /// In en, this message translates to:
  /// **'Search manually'**
  String get metadataManualOption;

  /// No description provided for @metadataFetchOptionHint.
  ///
  /// In en, this message translates to:
  /// **'Use the linked entry or look for an exact match.'**
  String get metadataFetchOptionHint;

  /// No description provided for @statusCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get statusCompleted;

  /// No description provided for @statusDropped.
  ///
  /// In en, this message translates to:
  /// **'Dropped'**
  String get statusDropped;

  /// No description provided for @timeShort.
  ///
  /// In en, this message translates to:
  /// **'{minutes}:{seconds}'**
  String timeShort(Object minutes, Object seconds);

  /// No description provided for @timeLong.
  ///
  /// In en, this message translates to:
  /// **'{hours}:{minutes}:{seconds}'**
  String timeLong(Object hours, Object minutes, Object seconds);

  /// No description provided for @fileSizeBytes.
  ///
  /// In en, this message translates to:
  /// **'{bytes} B'**
  String fileSizeBytes(Object bytes);

  /// No description provided for @fileSizeKb.
  ///
  /// In en, this message translates to:
  /// **'{kb} KB'**
  String fileSizeKb(Object kb);

  /// No description provided for @fileSizeMb.
  ///
  /// In en, this message translates to:
  /// **'{mb} MB'**
  String fileSizeMb(Object mb);

  /// No description provided for @fileSizeGb.
  ///
  /// In en, this message translates to:
  /// **'{gb} GB'**
  String fileSizeGb(Object gb);

  /// No description provided for @settingsAccessibility.
  ///
  /// In en, this message translates to:
  /// **'Accessibility'**
  String get settingsAccessibility;

  /// No description provided for @settingsReduceMotionDescription.
  ///
  /// In en, this message translates to:
  /// **'Use instant transitions and remove decorative motion.'**
  String get settingsReduceMotionDescription;

  /// No description provided for @libraryTitleCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 title} other{{count} titles}}'**
  String libraryTitleCount(num count);

  /// No description provided for @libraryClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get libraryClearSearch;

  /// No description provided for @libraryResetFilters.
  ///
  /// In en, this message translates to:
  /// **'Reset filters'**
  String get libraryResetFilters;

  /// No description provided for @libraryFilterGenres.
  ///
  /// In en, this message translates to:
  /// **'Filter by genre'**
  String get libraryFilterGenres;

  /// No description provided for @libraryFilterGenresActive.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 genre filter active} other{{count} genre filters active}}'**
  String libraryFilterGenresActive(int count);

  /// No description provided for @genreFilterTitle.
  ///
  /// In en, this message translates to:
  /// **'Filter by genre'**
  String get genreFilterTitle;

  /// No description provided for @genreFilterNoGenres.
  ///
  /// In en, this message translates to:
  /// **'No genres'**
  String get genreFilterNoGenres;

  /// No description provided for @genreFilterClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get genreFilterClear;

  /// No description provided for @genreFilterMixedSources.
  ///
  /// In en, this message translates to:
  /// **'Genres in this library come from more than one source ({sources}). Labels are shown exactly as saved and may differ.'**
  String genreFilterMixedSources(String sources);

  /// No description provided for @libraryNavigation.
  ///
  /// In en, this message translates to:
  /// **'Library navigation'**
  String get libraryNavigation;

  /// No description provided for @libraryBrowse.
  ///
  /// In en, this message translates to:
  /// **'Your local anime collection'**
  String get libraryBrowse;

  /// No description provided for @libraryScanError.
  ///
  /// In en, this message translates to:
  /// **'Unable to scan the folder. Check access and try again.'**
  String get libraryScanError;

  /// No description provided for @scanPartial.
  ///
  /// In en, this message translates to:
  /// **'Scan incomplete. Imported titles are kept.'**
  String get scanPartial;

  /// No description provided for @scanPartialDenied.
  ///
  /// In en, this message translates to:
  /// **'Scan incomplete. Reconnect folders with denied access.'**
  String get scanPartialDenied;

  /// No description provided for @scanPartialWrite.
  ///
  /// In en, this message translates to:
  /// **'Titles imported. Couldn’t save the folder.'**
  String get scanPartialWrite;

  /// No description provided for @scanAccessDenied.
  ///
  /// In en, this message translates to:
  /// **'Folder access denied. Select the folder again to reconnect.'**
  String get scanAccessDenied;

  /// No description provided for @scanMissing.
  ///
  /// In en, this message translates to:
  /// **'Folder not found. Check its location.'**
  String get scanMissing;

  /// No description provided for @scanUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Folder temporarily unavailable. Try again later.'**
  String get scanUnavailable;

  /// No description provided for @scanTimedOut.
  ///
  /// In en, this message translates to:
  /// **'The folder took too long to respond.'**
  String get scanTimedOut;

  /// No description provided for @scanWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save scan changes. Check storage and retry.'**
  String get scanWriteFailed;

  /// No description provided for @scanSkippedItem.
  ///
  /// In en, this message translates to:
  /// **'Skipped: {name}'**
  String scanSkippedItem(String name);

  /// No description provided for @libraryMetadataWarning.
  ///
  /// In en, this message translates to:
  /// **'Local files imported. Some online metadata could not be loaded.'**
  String get libraryMetadataWarning;

  /// No description provided for @commonSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to save. Check the title for duplicates and try again.'**
  String get commonSaveFailed;

  /// No description provided for @commonRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get commonRetry;

  /// No description provided for @playerLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to open this video'**
  String get playerLoadFailed;

  /// No description provided for @playerLoadFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Check that the file is available and can be decoded, then try again.'**
  String get playerLoadFailedBody;

  /// No description provided for @playerMissingBody.
  ///
  /// In en, this message translates to:
  /// **'The file was not found in the selected folder. Check that it still exists, then try again.'**
  String get playerMissingBody;

  /// No description provided for @playerAccessDeniedBody.
  ///
  /// In en, this message translates to:
  /// **'Storage access was denied. Choose another file or check access to this folder.'**
  String get playerAccessDeniedBody;

  /// No description provided for @playerUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Video temporarily unavailable'**
  String get playerUnavailableTitle;

  /// No description provided for @playerUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'Storage did not respond. Your saved progress is kept. Try again.'**
  String get playerUnavailableBody;

  /// No description provided for @playerIncompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not verify this video'**
  String get playerIncompleteTitle;

  /// No description provided for @playerIncompleteBody.
  ///
  /// In en, this message translates to:
  /// **'Storage returned incomplete details. Try again.'**
  String get playerIncompleteBody;

  /// No description provided for @startupFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to start the application'**
  String get startupFailed;

  /// No description provided for @startupFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Try again to resume from this step.'**
  String get startupFailedBody;

  /// No description provided for @startupWaiting.
  ///
  /// In en, this message translates to:
  /// **'Starting the application'**
  String get startupWaiting;

  /// No description provided for @startupWaitingBody.
  ///
  /// In en, this message translates to:
  /// **'This step is still running. If it stays here, close and reopen the app.'**
  String get startupWaitingBody;

  /// No description provided for @startupMedia.
  ///
  /// In en, this message translates to:
  /// **'Starting the media engine'**
  String get startupMedia;

  /// No description provided for @startupSettings.
  ///
  /// In en, this message translates to:
  /// **'Loading settings'**
  String get startupSettings;

  /// No description provided for @startupStorage.
  ///
  /// In en, this message translates to:
  /// **'Accessing local storage'**
  String get startupStorage;

  /// No description provided for @startupAnime.
  ///
  /// In en, this message translates to:
  /// **'Opening the anime library'**
  String get startupAnime;

  /// No description provided for @startupManga.
  ///
  /// In en, this message translates to:
  /// **'Opening the manga library'**
  String get startupManga;

  /// No description provided for @startupApplication.
  ///
  /// In en, this message translates to:
  /// **'Setting up the application'**
  String get startupApplication;

  /// No description provided for @librarySort.
  ///
  /// In en, this message translates to:
  /// **'Sort library'**
  String get librarySort;

  /// No description provided for @librarySortTitle.
  ///
  /// In en, this message translates to:
  /// **'Title A–Z'**
  String get librarySortTitle;

  /// No description provided for @librarySortAdded.
  ///
  /// In en, this message translates to:
  /// **'Recently added'**
  String get librarySortAdded;

  /// No description provided for @librarySortWatched.
  ///
  /// In en, this message translates to:
  /// **'Last watched'**
  String get librarySortWatched;

  /// No description provided for @librarySortProgress.
  ///
  /// In en, this message translates to:
  /// **'Watch progress'**
  String get librarySortProgress;

  /// No description provided for @libraryGrid.
  ///
  /// In en, this message translates to:
  /// **'Grid view'**
  String get libraryGrid;

  /// No description provided for @libraryList.
  ///
  /// In en, this message translates to:
  /// **'List view'**
  String get libraryList;

  /// No description provided for @libraryContinueWatching.
  ///
  /// In en, this message translates to:
  /// **'Continue watching'**
  String get libraryContinueWatching;

  /// No description provided for @libraryResumePoint.
  ///
  /// In en, this message translates to:
  /// **'Ep. {episode} · {time}'**
  String libraryResumePoint(int episode, String time);

  /// No description provided for @detailsReadLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get detailsReadLess;

  /// No description provided for @detailsSavedPosition.
  ///
  /// In en, this message translates to:
  /// **'Resume at {time}'**
  String detailsSavedPosition(Object time);

  /// No description provided for @settingsClearConfirmation.
  ///
  /// In en, this message translates to:
  /// **'Type DELETE to confirm'**
  String get settingsClearConfirmation;

  /// No description provided for @settingsViewLogs.
  ///
  /// In en, this message translates to:
  /// **'View application logs'**
  String get settingsViewLogs;

  /// No description provided for @settingsDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get settingsDiagnostics;

  /// No description provided for @settingsRawLogWarning.
  ///
  /// In en, this message translates to:
  /// **'Raw logs can contain private details. Use a diagnostic report to share safely.'**
  String get settingsRawLogWarning;

  /// No description provided for @settingsCreateReport.
  ///
  /// In en, this message translates to:
  /// **'Create diagnostic report'**
  String get settingsCreateReport;

  /// No description provided for @settingsCreateReportHint.
  ///
  /// In en, this message translates to:
  /// **'Review a filtered ZIP before choosing where to share it.'**
  String get settingsCreateReportHint;

  /// No description provided for @diagnosticTitle.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic report'**
  String get diagnosticTitle;

  /// No description provided for @diagnosticPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Includes the app version, device model, Android version, selected settings, library counts and recent events. Excludes media names, paths, notes, raw messages and stack traces.'**
  String get diagnosticPrivacy;

  /// No description provided for @diagnosticPreview.
  ///
  /// In en, this message translates to:
  /// **'Review files'**
  String get diagnosticPreview;

  /// No description provided for @diagnosticSummary.
  ///
  /// In en, this message translates to:
  /// **'{count} events · {size} KB'**
  String diagnosticSummary(int count, int size);

  /// No description provided for @diagnosticPrevious.
  ///
  /// In en, this message translates to:
  /// **'Include previous session'**
  String get diagnosticPrevious;

  /// No description provided for @diagnosticUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Previous session unavailable. Only this session is included.'**
  String get diagnosticUnavailable;

  /// No description provided for @diagnosticScope.
  ///
  /// In en, this message translates to:
  /// **'Up to 200 recent events per session. Nothing is sent automatically.'**
  String get diagnosticScope;

  /// No description provided for @diagnosticPartial.
  ///
  /// In en, this message translates to:
  /// **'Some report details are unavailable. Review the files before sharing.'**
  String get diagnosticPartial;

  /// No description provided for @diagnosticStartup.
  ///
  /// In en, this message translates to:
  /// **'Includes recent events and available app and device details. Library counts and settings are omitted.'**
  String get diagnosticStartup;

  /// No description provided for @diagnosticShareTimeout.
  ///
  /// In en, this message translates to:
  /// **'Sharing took too long. Check whether the Android chooser opened before trying again.'**
  String get diagnosticShareTimeout;

  /// No description provided for @diagnosticShare.
  ///
  /// In en, this message translates to:
  /// **'Share ZIP'**
  String get diagnosticShare;

  /// No description provided for @diagnosticAdvice.
  ///
  /// In en, this message translates to:
  /// **'Choose a trusted recipient. Include what you did, what you expected and what happened in your message.'**
  String get diagnosticAdvice;

  /// No description provided for @diagnosticCreateFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not prepare the report. Try again.'**
  String get diagnosticCreateFailed;

  /// No description provided for @diagnosticShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open sharing. Check your available storage and try again.'**
  String get diagnosticShareFailed;

  /// No description provided for @diagnosticEmpty.
  ///
  /// In en, this message translates to:
  /// **'No events recorded.'**
  String get diagnosticEmpty;

  /// No description provided for @commonOperationFailed.
  ///
  /// In en, this message translates to:
  /// **'The operation could not be completed. Try again.'**
  String get commonOperationFailed;

  /// No description provided for @libraryScanCancelled.
  ///
  /// In en, this message translates to:
  /// **'Scan cancelled. Already imported files are kept.'**
  String get libraryScanCancelled;

  /// No description provided for @readerPreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Manga reader preview'**
  String get readerPreviewTitle;

  /// No description provided for @readerPreviewDescription.
  ///
  /// In en, this message translates to:
  /// **'Try reading modes and gestures on test pages.'**
  String get readerPreviewDescription;

  /// No description provided for @readerReadingMode.
  ///
  /// In en, this message translates to:
  /// **'Reading mode'**
  String get readerReadingMode;

  /// No description provided for @readerModeRtl.
  ///
  /// In en, this message translates to:
  /// **'Right to left (manga)'**
  String get readerModeRtl;

  /// No description provided for @readerModeLtr.
  ///
  /// In en, this message translates to:
  /// **'Left to right'**
  String get readerModeLtr;

  /// No description provided for @readerModeVertical.
  ///
  /// In en, this message translates to:
  /// **'Vertical pages'**
  String get readerModeVertical;

  /// No description provided for @readerModeStrip.
  ///
  /// In en, this message translates to:
  /// **'Webtoon'**
  String get readerModeStrip;

  /// No description provided for @readerModeStripGaps.
  ///
  /// In en, this message translates to:
  /// **'Webtoon with gaps'**
  String get readerModeStripGaps;

  /// No description provided for @readerGoToPage.
  ///
  /// In en, this message translates to:
  /// **'Go to page'**
  String get readerGoToPage;

  /// No description provided for @readerNextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get readerNextPage;

  /// No description provided for @readerPreviousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get readerPreviousPage;

  /// No description provided for @readerSamplePage.
  ///
  /// In en, this message translates to:
  /// **'Test page {page}'**
  String readerSamplePage(int page);

  /// No description provided for @readerPageOf.
  ///
  /// In en, this message translates to:
  /// **'{page} / {total}'**
  String readerPageOf(int page, int total);

  /// No description provided for @libraryMediaSwitchLabel.
  ///
  /// In en, this message translates to:
  /// **'Switch library media'**
  String get libraryMediaSwitchLabel;

  /// No description provided for @libraryMediaAnime.
  ///
  /// In en, this message translates to:
  /// **'Anime'**
  String get libraryMediaAnime;

  /// No description provided for @libraryMediaManga.
  ///
  /// In en, this message translates to:
  /// **'Manga'**
  String get libraryMediaManga;

  /// No description provided for @librarySearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get librarySearch;

  /// No description provided for @libraryDrawerBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse'**
  String get libraryDrawerBrowse;

  /// No description provided for @libraryDrawerStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get libraryDrawerStatus;

  /// No description provided for @mangaLibraryTitle.
  ///
  /// In en, this message translates to:
  /// **'Manga library'**
  String get mangaLibraryTitle;

  /// No description provided for @mangaTitleCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 manga} other{{count} manga}}'**
  String mangaTitleCount(int count);

  /// No description provided for @mangaEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Your manga library is empty'**
  String get mangaEmptyTitle;

  /// No description provided for @mangaEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Add a folder with chapter images or .cbz/.cbr/.rar archives. Files stay on your device.'**
  String get mangaEmptyBody;

  /// No description provided for @mangaAddFolder.
  ///
  /// In en, this message translates to:
  /// **'Add manga folder'**
  String get mangaAddFolder;

  /// No description provided for @mangaFolders.
  ///
  /// In en, this message translates to:
  /// **'Manga folders'**
  String get mangaFolders;

  /// No description provided for @mangaRescan.
  ///
  /// In en, this message translates to:
  /// **'Rescan manga'**
  String get mangaRescan;

  /// No description provided for @mangaRemoveFolder.
  ///
  /// In en, this message translates to:
  /// **'Remove folder'**
  String get mangaRemoveFolder;

  /// No description provided for @mangaRemoveFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove manga folder?'**
  String get mangaRemoveFolderTitle;

  /// No description provided for @mangaRemoveFolderBody.
  ///
  /// In en, this message translates to:
  /// **'Scanned manga from this folder will be removed from Hialyth. Files on disk are not deleted.'**
  String get mangaRemoveFolderBody;

  /// No description provided for @mangaScanning.
  ///
  /// In en, this message translates to:
  /// **'Scanning manga...'**
  String get mangaScanning;

  /// No description provided for @mangaScanFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to scan the manga folder. Check access and try again.'**
  String get mangaScanFailed;

  /// No description provided for @mangaFolderAdded.
  ///
  /// In en, this message translates to:
  /// **'Manga folder added'**
  String get mangaFolderAdded;

  /// No description provided for @mangaNoMangaFound.
  ///
  /// In en, this message translates to:
  /// **'No manga found in this folder'**
  String get mangaNoMangaFound;

  /// No description provided for @mangaScanWarnings.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 warning during scan} other{{count} warnings during scan}}'**
  String mangaScanWarnings(int count);

  /// No description provided for @mangaContinueProgress.
  ///
  /// In en, this message translates to:
  /// **'Continue: Ch. {chapter} · p. {page}'**
  String mangaContinueProgress(int chapter, int page);

  /// No description provided for @mangaNotStarted.
  ///
  /// In en, this message translates to:
  /// **'Not started'**
  String get mangaNotStarted;

  /// No description provided for @mangaDetailsPosition.
  ///
  /// In en, this message translates to:
  /// **'Ch. {chapter} · p. {page}'**
  String mangaDetailsPosition(int chapter, int page);

  /// No description provided for @mangaChooseChapter.
  ///
  /// In en, this message translates to:
  /// **'Choose chapter'**
  String get mangaChooseChapter;

  /// No description provided for @mangaChapterSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Chapters'**
  String get mangaChapterSheetTitle;

  /// No description provided for @mangaChapterNumber.
  ///
  /// In en, this message translates to:
  /// **'Chapter {number}'**
  String mangaChapterNumber(int number);

  /// No description provided for @mangaReaderChapterPosition.
  ///
  /// In en, this message translates to:
  /// **'Chapter {chapter} of {count}'**
  String mangaReaderChapterPosition(int chapter, int count);

  /// No description provided for @mangaChapterPageCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page} other{{count} pages}}'**
  String mangaChapterPageCount(int count);

  /// No description provided for @mangaCoverSemantics.
  ///
  /// In en, this message translates to:
  /// **'Cover for {title}'**
  String mangaCoverSemantics(String title);

  /// No description provided for @mangaSetCover.
  ///
  /// In en, this message translates to:
  /// **'Set cover'**
  String get mangaSetCover;

  /// No description provided for @mangaResetCover.
  ///
  /// In en, this message translates to:
  /// **'Reset cover'**
  String get mangaResetCover;

  /// No description provided for @mangaCoverPage.
  ///
  /// In en, this message translates to:
  /// **'Page number'**
  String get mangaCoverPage;

  /// No description provided for @mangaCoverError.
  ///
  /// In en, this message translates to:
  /// **'Could not load this cover'**
  String get mangaCoverError;

  /// No description provided for @mangaCoverLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading cover'**
  String get mangaCoverLoading;

  /// No description provided for @mangaCoverMissing.
  ///
  /// In en, this message translates to:
  /// **'No cover'**
  String get mangaCoverMissing;

  /// No description provided for @mangaCoverUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Cover unavailable'**
  String get mangaCoverUnavailable;

  /// No description provided for @mangaCoverFocus.
  ///
  /// In en, this message translates to:
  /// **'Spread crop'**
  String get mangaCoverFocus;

  /// No description provided for @mangaCoverFocusHint.
  ///
  /// In en, this message translates to:
  /// **'Used for two-page spread covers'**
  String get mangaCoverFocusHint;

  /// No description provided for @mangaCoverFocusLeft.
  ///
  /// In en, this message translates to:
  /// **'Left'**
  String get mangaCoverFocusLeft;

  /// No description provided for @mangaCoverFocusCenter.
  ///
  /// In en, this message translates to:
  /// **'Center'**
  String get mangaCoverFocusCenter;

  /// No description provided for @mangaCoverFocusRight.
  ///
  /// In en, this message translates to:
  /// **'Right'**
  String get mangaCoverFocusRight;

  /// No description provided for @mangaReaderImageError.
  ///
  /// In en, this message translates to:
  /// **'Page failed to load'**
  String get mangaReaderImageError;

  /// No description provided for @mangaReaderPageTooLarge.
  ///
  /// In en, this message translates to:
  /// **'This page is too large to open safely.'**
  String get mangaReaderPageTooLarge;

  /// No description provided for @mangaReaderEntryCorrupt.
  ///
  /// In en, this message translates to:
  /// **'The page in this archive is damaged. Repair or replace the archive, then retry.'**
  String get mangaReaderEntryCorrupt;

  /// No description provided for @mangaReaderPageEmpty.
  ///
  /// In en, this message translates to:
  /// **'This page contains no image data.'**
  String get mangaReaderPageEmpty;

  /// No description provided for @mangaReaderEmptyChapter.
  ///
  /// In en, this message translates to:
  /// **'This chapter has no pages.'**
  String get mangaReaderEmptyChapter;

  /// No description provided for @mangaReaderLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open manga'**
  String get mangaReaderLoadFailed;

  /// No description provided for @mangaReaderLoadFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load the chapters or reading position. Try again.'**
  String get mangaReaderLoadFailedBody;

  /// No description provided for @mangaReaderUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Manga unavailable'**
  String get mangaReaderUnavailable;

  /// No description provided for @mangaReaderUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'This manga is no longer in the library. Check the folder and rescan it.'**
  String get mangaReaderUnavailableBody;

  /// No description provided for @mangaProgressSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save your reading position. Try again before leaving.'**
  String get mangaProgressSaveFailed;

  /// No description provided for @mangaCompletionFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t mark this manga as finished. Try again.'**
  String get mangaCompletionFailed;

  /// No description provided for @mangaCompletionMirrorFailed.
  ///
  /// In en, this message translates to:
  /// **'Marked as finished. Couldn’t update your reading position in settings.'**
  String get mangaCompletionMirrorFailed;

  /// No description provided for @mangaCompletionReloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Marked as finished. Couldn’t reload the manga.'**
  String get mangaCompletionReloadFailed;

  /// No description provided for @mangaReaderLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading page...'**
  String get mangaReaderLoading;

  /// No description provided for @mangaReaderRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get mangaReaderRetry;

  /// No description provided for @mangaReaderPageSemantics.
  ///
  /// In en, this message translates to:
  /// **'Page {page}'**
  String mangaReaderPageSemantics(int page);

  /// No description provided for @mangaNextChapter.
  ///
  /// In en, this message translates to:
  /// **'Next chapter'**
  String get mangaNextChapter;

  /// No description provided for @mangaFinishManga.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get mangaFinishManga;

  /// No description provided for @mangaProgressUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Position unavailable'**
  String get mangaProgressUnavailable;

  /// No description provided for @mangaProgressUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'The saved chapter is no longer available. Choose a chapter to continue reading; the saved position is kept until then.'**
  String get mangaProgressUnavailableBody;

  /// No description provided for @mangaProgressCorrupt.
  ///
  /// In en, this message translates to:
  /// **'Saved position could not be read'**
  String get mangaProgressCorrupt;

  /// No description provided for @mangaProgressCorruptBody.
  ///
  /// In en, this message translates to:
  /// **'The saved reading position was preserved in quarantine so it is not overwritten silently. Choose a chapter to continue reading.'**
  String get mangaProgressCorruptBody;

  /// No description provided for @mangaRestorePartial.
  ///
  /// In en, this message translates to:
  /// **'Removed from ignored items, but the folder could not be rescanned. Try scanning again.'**
  String get mangaRestorePartial;

  /// No description provided for @mangaMergedPartial.
  ///
  /// In en, this message translates to:
  /// **'The titles were merged, but some duplicate details could not be cleaned up.'**
  String get mangaMergedPartial;

  /// No description provided for @mangaChapterNoticeClose.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get mangaChapterNoticeClose;

  /// No description provided for @settingsMangaIndexing.
  ///
  /// In en, this message translates to:
  /// **'Indexing'**
  String get settingsMangaIndexing;

  /// No description provided for @settingsMangaIndexingDescription.
  ///
  /// In en, this message translates to:
  /// **'Manga duplicate handling and ignored titles'**
  String get settingsMangaIndexingDescription;

  /// No description provided for @mangaCollapseDownloadCopiesTitle.
  ///
  /// In en, this message translates to:
  /// **'Collapse identical download copies'**
  String get mangaCollapseDownloadCopiesTitle;

  /// No description provided for @mangaCollapseDownloadCopiesDescription.
  ///
  /// In en, this message translates to:
  /// **'Show files such as Volume 1.cbz and Volume 1 (1).cbz together when all pages match. Separate from auto-merge; applies on the next scan. On by default.'**
  String get mangaCollapseDownloadCopiesDescription;

  /// No description provided for @mangaAutoMergeTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto-merge duplicate manga'**
  String get mangaAutoMergeTitle;

  /// No description provided for @mangaAutoMergeDescription.
  ///
  /// In en, this message translates to:
  /// **'Combine identical chapters or volumes into one assembled unit. Off by default.'**
  String get mangaAutoMergeDescription;

  /// No description provided for @mangaIgnoredTitle.
  ///
  /// In en, this message translates to:
  /// **'Ignored items'**
  String get mangaIgnoredTitle;

  /// No description provided for @mangaIgnoredEmpty.
  ///
  /// In en, this message translates to:
  /// **'No ignored manga or chapters.'**
  String get mangaIgnoredEmpty;

  /// No description provided for @mangaIgnoredSeriesLabel.
  ///
  /// In en, this message translates to:
  /// **'Series'**
  String get mangaIgnoredSeriesLabel;

  /// No description provided for @mangaIgnoredChapterLabel.
  ///
  /// In en, this message translates to:
  /// **'Chapter / volume'**
  String get mangaIgnoredChapterLabel;

  /// No description provided for @mangaIgnoredNote.
  ///
  /// In en, this message translates to:
  /// **'Ignored items are skipped on rescans. Files on disk are untouched.'**
  String get mangaIgnoredNote;

  /// No description provided for @mangaRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get mangaRestore;

  /// No description provided for @mangaRestored.
  ///
  /// In en, this message translates to:
  /// **'Restored. Rescan started.'**
  String get mangaRestored;

  /// No description provided for @mangaDuplicateBadge.
  ///
  /// In en, this message translates to:
  /// **'Duplicate'**
  String get mangaDuplicateBadge;

  /// No description provided for @mangaDuplicateHintTitle.
  ///
  /// In en, this message translates to:
  /// **'Duplicates can be handled'**
  String get mangaDuplicateHintTitle;

  /// No description provided for @mangaDuplicateHintBody.
  ///
  /// In en, this message translates to:
  /// **'Identical chapters or volumes were found. Merge them into one unit or hide an extra copy from a card or chapter menu.'**
  String get mangaDuplicateHintBody;

  /// No description provided for @mangaDuplicateHintDismiss.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get mangaDuplicateHintDismiss;

  /// No description provided for @mangaDuplicateActions.
  ///
  /// In en, this message translates to:
  /// **'Duplicate actions'**
  String get mangaDuplicateActions;

  /// No description provided for @mangaMergeDuplicates.
  ///
  /// In en, this message translates to:
  /// **'Merge duplicates'**
  String get mangaMergeDuplicates;

  /// No description provided for @mangaHideExtraCopy.
  ///
  /// In en, this message translates to:
  /// **'Hide extra copy'**
  String get mangaHideExtraCopy;

  /// No description provided for @mangaMergedBadge.
  ///
  /// In en, this message translates to:
  /// **'Merged · {count} sources'**
  String mangaMergedBadge(int count);

  /// No description provided for @mangaRemoveFromLibrary.
  ///
  /// In en, this message translates to:
  /// **'Remove from library'**
  String get mangaRemoveFromLibrary;

  /// No description provided for @mangaDetailsRemoveShort.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get mangaDetailsRemoveShort;

  /// No description provided for @mangaRemoveTitleConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove \"{title}\" from library?'**
  String mangaRemoveTitleConfirmTitle(String title);

  /// No description provided for @mangaRemoveTitleConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This title will be ignored on rescans and its record, cached cover and progress will be removed. Files on disk are not deleted. Restore it from Settings → Indexing.'**
  String get mangaRemoveTitleConfirmBody;

  /// No description provided for @mangaRemoveChapterConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove \"{chapter}\" from library?'**
  String mangaRemoveChapterConfirmTitle(String chapter);

  /// No description provided for @mangaRemoveChapterConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This chapter or source will be ignored on rescans and removed from the record. Files on disk are not deleted. Restore it from Settings → Indexing.'**
  String get mangaRemoveChapterConfirmBody;

  /// No description provided for @mangaRemoveAssembledChapterConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This assembled chapter and its {count} sources will be ignored on rescans and removed from the record. Files on disk are not deleted. Restore them from Settings → Indexing.'**
  String mangaRemoveAssembledChapterConfirmBody(int count);

  /// No description provided for @mangaHideChapterConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Hide \"{chapter}\"?'**
  String mangaHideChapterConfirmTitle(String chapter);

  /// No description provided for @mangaHideChapterConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This extra copy will be ignored on rescans and removed from the record. Files on disk are not deleted. Restore it from Settings → Indexing.'**
  String get mangaHideChapterConfirmBody;

  /// No description provided for @mangaChaptersButton.
  ///
  /// In en, this message translates to:
  /// **'Chapters'**
  String get mangaChaptersButton;

  /// No description provided for @mangaChapterActions.
  ///
  /// In en, this message translates to:
  /// **'Chapter actions'**
  String get mangaChapterActions;

  /// No description provided for @mangaChapterPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous chapter'**
  String get mangaChapterPrevious;

  /// No description provided for @mangaChapterNext.
  ///
  /// In en, this message translates to:
  /// **'Next chapter'**
  String get mangaChapterNext;

  /// No description provided for @mangaChapterCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current'**
  String get mangaChapterCurrent;

  /// No description provided for @mangaChapterProgressPage.
  ///
  /// In en, this message translates to:
  /// **'Saved page {page}'**
  String mangaChapterProgressPage(int page);

  /// No description provided for @mangaDetailsTitle.
  ///
  /// In en, this message translates to:
  /// **'Manga details'**
  String get mangaDetailsTitle;

  /// No description provided for @mangaDetailsAction.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get mangaDetailsAction;

  /// No description provided for @mangaReadContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue reading'**
  String get mangaReadContinue;

  /// No description provided for @mangaReadStart.
  ///
  /// In en, this message translates to:
  /// **'Start reading'**
  String get mangaReadStart;

  /// No description provided for @mangaDetailsDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get mangaDetailsDescription;

  /// No description provided for @mangaDetailsAlternativeTitles.
  ///
  /// In en, this message translates to:
  /// **'Alternative titles'**
  String get mangaDetailsAlternativeTitles;

  /// No description provided for @mangaDetailsAuthor.
  ///
  /// In en, this message translates to:
  /// **'Author'**
  String get mangaDetailsAuthor;

  /// No description provided for @mangaDetailsStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get mangaDetailsStatus;

  /// No description provided for @mangaDetailsYear.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get mangaDetailsYear;

  /// No description provided for @metadataSearchTitle.
  ///
  /// In en, this message translates to:
  /// **'Search {source}'**
  String metadataSearchTitle(String source);

  /// No description provided for @metadataSourceLabel.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get metadataSourceLabel;

  /// No description provided for @metadataAnimeSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Anime title'**
  String get metadataAnimeSearchHint;

  /// No description provided for @mangaMetadataSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Manga title'**
  String get mangaMetadataSearchHint;

  /// No description provided for @metadataSourceOverrideHint.
  ///
  /// In en, this message translates to:
  /// **'Not your default source. Genres and matches may differ.'**
  String get metadataSourceOverrideHint;

  /// No description provided for @metadataNoResults.
  ///
  /// In en, this message translates to:
  /// **'Nothing found on {source}'**
  String metadataNoResults(String source);

  /// No description provided for @metadataSearchAction.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get metadataSearchAction;

  /// No description provided for @metadataUpdated.
  ///
  /// In en, this message translates to:
  /// **'Metadata updated'**
  String get metadataUpdated;

  /// No description provided for @metadataFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to fetch metadata'**
  String get metadataFailed;

  /// No description provided for @metadataEmpty.
  ///
  /// In en, this message translates to:
  /// **'No matches found.'**
  String get metadataEmpty;

  /// No description provided for @metadataAmbiguous.
  ///
  /// In en, this message translates to:
  /// **'No unique match. Use manual search to choose a title.'**
  String get metadataAmbiguous;

  /// No description provided for @metadataOffline.
  ///
  /// In en, this message translates to:
  /// **'Cannot reach the source. Check your connection and try again.'**
  String get metadataOffline;

  /// No description provided for @metadataTimeout.
  ///
  /// In en, this message translates to:
  /// **'The lookup timed out. Try again later.'**
  String get metadataTimeout;

  /// No description provided for @metadataRateLimited.
  ///
  /// In en, this message translates to:
  /// **'The source limits requests. Try again later.'**
  String get metadataRateLimited;

  /// No description provided for @metadataRetryAfter.
  ///
  /// In en, this message translates to:
  /// **'Request limit reached. Try again in {seconds} s.'**
  String metadataRetryAfter(int seconds);

  /// No description provided for @metadataRemoteFailure.
  ///
  /// In en, this message translates to:
  /// **'The source could not complete the request. Try again later.'**
  String get metadataRemoteFailure;

  /// No description provided for @metadataInvalidResponse.
  ///
  /// In en, this message translates to:
  /// **'The source returned invalid data.'**
  String get metadataInvalidResponse;

  /// No description provided for @metadataWriteRejected.
  ///
  /// In en, this message translates to:
  /// **'Could not save metadata. Check the title and retry.'**
  String get metadataWriteRejected;

  /// No description provided for @metadataCoverUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Metadata saved. The cover could not be updated.'**
  String get metadataCoverUnavailable;

  /// No description provided for @metadataConflictsUnknown.
  ///
  /// In en, this message translates to:
  /// **'Could not check the library. Existing titles may use other sources. Keep their saved metadata and switch the default for new lookups?'**
  String get metadataConflictsUnknown;

  /// No description provided for @libraryUnclassified.
  ///
  /// In en, this message translates to:
  /// **'Files with no usable title: {count}.'**
  String libraryUnclassified(int count);

  /// No description provided for @metadataSearchOptionHint.
  ///
  /// In en, this message translates to:
  /// **'Pick a match from {source} results'**
  String metadataSearchOptionHint(String source);

  /// No description provided for @metadataDetailsNone.
  ///
  /// In en, this message translates to:
  /// **'No metadata yet. Lookup uses {source} and works offline once cached.'**
  String metadataDetailsNone(String source);

  /// No description provided for @settingsMetadataSources.
  ///
  /// In en, this message translates to:
  /// **'Metadata sources'**
  String get settingsMetadataSources;

  /// No description provided for @settingsAnimeMetadataSource.
  ///
  /// In en, this message translates to:
  /// **'Anime source'**
  String get settingsAnimeMetadataSource;

  /// No description provided for @settingsMangaMetadataSource.
  ///
  /// In en, this message translates to:
  /// **'Manga source'**
  String get settingsMangaMetadataSource;

  /// No description provided for @settingsMetadataSourcesNote.
  ///
  /// In en, this message translates to:
  /// **'Genres come directly from each site and are not translated. Mixing sources can reduce genre filter consistency.'**
  String get settingsMetadataSourcesNote;

  /// No description provided for @metadataSourceSwitchTitle.
  ///
  /// In en, this message translates to:
  /// **'Switch {kind} metadata source?'**
  String metadataSourceSwitchTitle(String kind);

  /// No description provided for @metadataSourceSwitchBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 title keeps its current metadata source.} other{{count} titles keep their current metadata sources.}} New lookups use {source}. Existing titles are not refreshed automatically; genres and descriptions may differ between sites (for example, Экшен vs Action).'**
  String metadataSourceSwitchBody(int count, String source);

  /// No description provided for @metadataSourceSwitchConfirm.
  ///
  /// In en, this message translates to:
  /// **'Switch'**
  String get metadataSourceSwitchConfirm;

  /// No description provided for @bulkRefreshAnimeTitle.
  ///
  /// In en, this message translates to:
  /// **'Refresh anime metadata'**
  String get bulkRefreshAnimeTitle;

  /// No description provided for @bulkRefreshMangaTitle.
  ///
  /// In en, this message translates to:
  /// **'Refresh manga metadata'**
  String get bulkRefreshMangaTitle;

  /// No description provided for @bulkRefreshSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Refresh titles with the active source'**
  String get bulkRefreshSubtitle;

  /// No description provided for @bulkRefreshUsesSource.
  ///
  /// In en, this message translates to:
  /// **'Uses {source}. Matching happens one title at a time; ambiguous titles stay unchanged for manual search.'**
  String bulkRefreshUsesSource(String source);

  /// No description provided for @bulkRefreshModeMissingMetadata.
  ///
  /// In en, this message translates to:
  /// **'Missing metadata only'**
  String get bulkRefreshModeMissingMetadata;

  /// No description provided for @bulkRefreshModeMissingMetadataDescription.
  ///
  /// In en, this message translates to:
  /// **'Titles without saved metadata'**
  String get bulkRefreshModeMissingMetadataDescription;

  /// No description provided for @bulkRefreshModeMissingGenres.
  ///
  /// In en, this message translates to:
  /// **'Missing genres only'**
  String get bulkRefreshModeMissingGenres;

  /// No description provided for @bulkRefreshModeMissingGenresDescription.
  ///
  /// In en, this message translates to:
  /// **'Titles that have metadata but no genres'**
  String get bulkRefreshModeMissingGenresDescription;

  /// No description provided for @bulkRefreshModeAll.
  ///
  /// In en, this message translates to:
  /// **'All titles from the active source'**
  String get bulkRefreshModeAll;

  /// No description provided for @bulkRefreshModeAllDescription.
  ///
  /// In en, this message translates to:
  /// **'Re-fetch every title using {source}'**
  String bulkRefreshModeAllDescription(String source);

  /// No description provided for @bulkRefreshStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get bulkRefreshStart;

  /// No description provided for @bulkRefreshCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel refresh'**
  String get bulkRefreshCancel;

  /// No description provided for @bulkRefreshRunning.
  ///
  /// In en, this message translates to:
  /// **'Refreshing {processed} of {total}'**
  String bulkRefreshRunning(int processed, int total);

  /// No description provided for @bulkRefreshCompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Metadata refresh complete'**
  String get bulkRefreshCompleteTitle;

  /// No description provided for @bulkRefreshCancelledTitle.
  ///
  /// In en, this message translates to:
  /// **'Metadata refresh cancelled'**
  String get bulkRefreshCancelledTitle;

  /// No description provided for @bulkRefreshReportUpdated.
  ///
  /// In en, this message translates to:
  /// **'Updated: {count}'**
  String bulkRefreshReportUpdated(int count);

  /// No description provided for @bulkRefreshReportSkipped.
  ///
  /// In en, this message translates to:
  /// **'Skipped: {count}'**
  String bulkRefreshReportSkipped(int count);

  /// No description provided for @bulkRefreshReportAmbiguous.
  ///
  /// In en, this message translates to:
  /// **'Left unchanged (ambiguous): {count}'**
  String bulkRefreshReportAmbiguous(int count);

  /// No description provided for @bulkRefreshReportFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed: {count}'**
  String bulkRefreshReportFailed(int count);

  /// No description provided for @bulkRefreshError.
  ///
  /// In en, this message translates to:
  /// **'Unable to start metadata refresh'**
  String get bulkRefreshError;

  /// No description provided for @bulkRefreshReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read the library. Check storage access and try again.'**
  String get bulkRefreshReadFailed;

  /// No description provided for @bulkRefreshStoppedTitle.
  ///
  /// In en, this message translates to:
  /// **'Metadata refresh stopped'**
  String get bulkRefreshStoppedTitle;

  /// No description provided for @bulkRefreshStoppedBody.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t finish metadata refresh. Try again.'**
  String get bulkRefreshStoppedBody;

  /// No description provided for @bulkRefreshStoppedAt.
  ///
  /// In en, this message translates to:
  /// **'Stopped after {processed} of {total}'**
  String bulkRefreshStoppedAt(int processed, int total);

  /// No description provided for @bulkRefreshRetryRemaining.
  ///
  /// In en, this message translates to:
  /// **'Retry uses the original source for failed and unfinished titles only.'**
  String get bulkRefreshRetryRemaining;

  /// No description provided for @bulkRefreshPartialTitle.
  ///
  /// In en, this message translates to:
  /// **'Some titles couldn’t be updated'**
  String get bulkRefreshPartialTitle;

  /// No description provided for @mangaDetailsMetadataSource.
  ///
  /// In en, this message translates to:
  /// **'Source: {source} · Updated {date}'**
  String mangaDetailsMetadataSource(String source, String date);

  /// No description provided for @mangaDetailsMetadataNone.
  ///
  /// In en, this message translates to:
  /// **'No metadata yet. Lookup uses Shikimori and works offline once cached.'**
  String get mangaDetailsMetadataNone;

  /// No description provided for @mangaMetadataSearchOptionHint.
  ///
  /// In en, this message translates to:
  /// **'Pick a match from Shikimori results'**
  String get mangaMetadataSearchOptionHint;

  /// No description provided for @mangaMetadataSearchTitle.
  ///
  /// In en, this message translates to:
  /// **'Search Shikimori'**
  String get mangaMetadataSearchTitle;

  /// No description provided for @mangaMetadataSearchAction.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get mangaMetadataSearchAction;

  /// No description provided for @mangaMetadataNoResults.
  ///
  /// In en, this message translates to:
  /// **'Nothing found on Shikimori'**
  String get mangaMetadataNoResults;

  /// No description provided for @mangaMetadataUpdated.
  ///
  /// In en, this message translates to:
  /// **'Metadata updated'**
  String get mangaMetadataUpdated;

  /// No description provided for @mangaMetadataFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to fetch metadata'**
  String get mangaMetadataFailed;

  /// No description provided for @mangaDetailsDuplicates.
  ///
  /// In en, this message translates to:
  /// **'Duplicates'**
  String get mangaDetailsDuplicates;

  /// No description provided for @mangaDetailsChapterCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 chapter} other{{count} chapters}}'**
  String mangaDetailsChapterCount(int count);

  /// No description provided for @settingsClearCacheTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear cached files'**
  String get settingsClearCacheTitle;

  /// No description provided for @settingsClearCacheDescription.
  ///
  /// In en, this message translates to:
  /// **'Removes generated covers, metadata images, and temporary archive copies. Library, settings, and media files on disk are kept.'**
  String get settingsClearCacheDescription;

  /// No description provided for @settingsClearCacheConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear cached files?'**
  String get settingsClearCacheConfirmTitle;

  /// No description provided for @settingsClearCacheConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Cached covers and temporary archive copies will be rebuilt when needed. Your library, settings, and media files are not deleted.'**
  String get settingsClearCacheConfirmBody;

  /// No description provided for @settingsClearCacheButton.
  ///
  /// In en, this message translates to:
  /// **'Clear cache'**
  String get settingsClearCacheButton;

  /// No description provided for @settingsAnimeLibraryTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove anime library'**
  String get settingsAnimeLibraryTitle;

  /// No description provided for @settingsAnimeLibraryDescription.
  ///
  /// In en, this message translates to:
  /// **'Removes indexed anime titles, watch progress, notes, and collections from Hialyth. Folders, settings, and video files on disk are kept.'**
  String get settingsAnimeLibraryDescription;

  /// No description provided for @settingsAnimeLibraryConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove anime library?'**
  String get settingsAnimeLibraryConfirmTitle;

  /// No description provided for @settingsAnimeLibraryConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This deletes all anime titles, progress, notes, and collections from Hialyth. Video files on disk are NOT deleted.'**
  String get settingsAnimeLibraryConfirmBody;

  /// No description provided for @settingsMangaLibraryTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove manga library'**
  String get settingsMangaLibraryTitle;

  /// No description provided for @settingsMangaLibraryDescription.
  ///
  /// In en, this message translates to:
  /// **'Removes indexed manga titles, reading progress, merge decisions, and ignore metadata from Hialyth. Folders, settings, and manga files on disk are kept.'**
  String get settingsMangaLibraryDescription;

  /// No description provided for @settingsMangaLibraryConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove manga library?'**
  String get settingsMangaLibraryConfirmTitle;

  /// No description provided for @settingsMangaLibraryConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This deletes all indexed manga titles, reading progress, merge decisions, and ignore entries from Hialyth. Manga files on disk are NOT deleted.'**
  String get settingsMangaLibraryConfirmBody;

  /// No description provided for @settingsResetSettingsSection.
  ///
  /// In en, this message translates to:
  /// **'Reset settings'**
  String get settingsResetSettingsSection;

  /// No description provided for @settingsResetAppearance.
  ///
  /// In en, this message translates to:
  /// **'Reset appearance settings'**
  String get settingsResetAppearance;

  /// No description provided for @settingsResetPlayback.
  ///
  /// In en, this message translates to:
  /// **'Reset playback settings'**
  String get settingsResetPlayback;

  /// No description provided for @settingsResetLibrary.
  ///
  /// In en, this message translates to:
  /// **'Reset library settings'**
  String get settingsResetLibrary;

  /// No description provided for @settingsResetReader.
  ///
  /// In en, this message translates to:
  /// **'Reset reader settings'**
  String get settingsResetReader;

  /// No description provided for @settingsResetIntegrations.
  ///
  /// In en, this message translates to:
  /// **'Reset integration settings'**
  String get settingsResetIntegrations;

  /// No description provided for @settingsResetAllSettings.
  ///
  /// In en, this message translates to:
  /// **'Reset all settings'**
  String get settingsResetAllSettings;

  /// No description provided for @settingsCategoryResetDescription.
  ///
  /// In en, this message translates to:
  /// **'Restores defaults for this category only. Other settings and library data are kept.'**
  String get settingsCategoryResetDescription;

  /// No description provided for @settingsCategoryResetConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Defaults for this settings category will be restored. Other categories and your library are kept.'**
  String get settingsCategoryResetConfirmBody;

  /// No description provided for @settingsResetButton.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get settingsResetButton;

  /// No description provided for @settingsResetAllSettingsDescription.
  ///
  /// In en, this message translates to:
  /// **'Restores all app settings to defaults. Indexed library titles and saved progress are kept; library folders are cleared.'**
  String get settingsResetAllSettingsDescription;

  /// No description provided for @settingsResetAllSettingsConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'All appearance, playback, library, reader, and integration settings return to defaults. Indexed titles and progress are kept; library folders are cleared.'**
  String get settingsResetAllSettingsConfirmBody;

  /// No description provided for @settingsResetPartialBody.
  ///
  /// In en, this message translates to:
  /// **'Completed: {done}. Remaining: {remaining}. Try again to finish only the remaining steps.'**
  String settingsResetPartialBody(String done, String remaining);

  /// No description provided for @settingsResetStepNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get settingsResetStepNone;

  /// No description provided for @settingsResetStepAnimeLibrary.
  ///
  /// In en, this message translates to:
  /// **'Anime library'**
  String get settingsResetStepAnimeLibrary;

  /// No description provided for @settingsResetStepAnimePreferences.
  ///
  /// In en, this message translates to:
  /// **'Anime preferences'**
  String get settingsResetStepAnimePreferences;

  /// No description provided for @settingsResetStepMangaLibrary.
  ///
  /// In en, this message translates to:
  /// **'Manga library'**
  String get settingsResetStepMangaLibrary;

  /// No description provided for @settingsResetStepMangaPreferences.
  ///
  /// In en, this message translates to:
  /// **'Manga preferences'**
  String get settingsResetStepMangaPreferences;

  /// No description provided for @settingsResetStepPreferences.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get settingsResetStepPreferences;

  /// No description provided for @settingsResetStepSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsResetStepSettings;

  /// No description provided for @settingsResetStepCovers.
  ///
  /// In en, this message translates to:
  /// **'Cached covers'**
  String get settingsResetStepCovers;

  /// No description provided for @settingsResetStepArchiveCache.
  ///
  /// In en, this message translates to:
  /// **'Archive cache'**
  String get settingsResetStepArchiveCache;

  /// No description provided for @settingsResetStepImageCache.
  ///
  /// In en, this message translates to:
  /// **'Image cache'**
  String get settingsResetStepImageCache;

  /// No description provided for @settingsFullResetTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset app data'**
  String get settingsFullResetTitle;

  /// No description provided for @settingsFullResetDescription.
  ///
  /// In en, this message translates to:
  /// **'Removes both libraries, saved progress, cached files, and all settings from Hialyth. Media files on disk are NOT deleted.'**
  String get settingsFullResetDescription;

  /// No description provided for @settingsFullResetConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset all app data?'**
  String get settingsFullResetConfirmTitle;

  /// No description provided for @settingsFullResetConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This deletes both libraries, progress, caches, and every preference from Hialyth. Your media files on disk are NOT deleted.'**
  String get settingsFullResetConfirmBody;

  /// No description provided for @settingsFullResetButton.
  ///
  /// In en, this message translates to:
  /// **'Reset app data'**
  String get settingsFullResetButton;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
