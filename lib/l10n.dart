import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';

/// Minimal EN/DE string table. The language follows the signed-in noemt account
/// (`language` from `/v1/session`) and falls back to the device language.
class L10n {
  L10n._();

  static const supportedLocales = [Locale('en'), Locale('de')];

  static final ValueNotifier<String> language = ValueNotifier<String>(
    deviceLanguage(),
  );

  static String deviceLanguage() {
    final code = PlatformDispatcher.instance.locale.languageCode.toLowerCase();
    return code == 'de' ? 'de' : 'en';
  }

  /// Accepts `de`, `de-DE`, `en`, `en_US`, … and ignores anything else.
  static void setLanguage(String? code) {
    final c = (code ?? '').trim().toLowerCase();
    if (c.startsWith('de')) {
      language.value = 'de';
    } else if (c.startsWith('en')) {
      language.value = 'en';
    }
  }

  static Locale get locale => Locale(language.value);

  /// Abbreviated weekday for [weekday] (DateTime.monday = 1 … sunday = 7).
  static String shortWeekday(int weekday) => (language.value == 'de'
      ? const ['Mo.', 'Di.', 'Mi.', 'Do.', 'Fr.', 'Sa.', 'So.']
      : const [
          'Mon',
          'Tue',
          'Wed',
          'Thu',
          'Fri',
          'Sat',
          'Sun',
        ])[(weekday - 1) % 7];

  static String t(String key, [Map<String, Object?> params = const {}]) {
    final table = language.value == 'de' ? kStringsDe : kStringsEn;
    var s = table[key] ?? kStringsEn[key] ?? key;
    params.forEach((k, v) => s = s.replaceAll('{$k}', '${v ?? ''}'));
    return s;
  }
}

/// Shorthand used by the widgets.
String tr(String key, [Map<String, Object?> params = const {}]) =>
    L10n.t(key, params);

const Map<String, String> kStringsEn = {
  'appTitle': 'noTV Mail',
  'loadMore': 'Load more',
  'newEvent': 'New event',
  'editEvent': 'Edit event',
  'save': 'Save',
  'eventTitle': 'Title',
  'start': 'Start',
  'end': 'End',
  'eventInvalid': 'Enter a title and an end after the start.',
  'deleteEventConfirm': 'Delete this event?',
  'retry': 'Try again',
  'cancel': 'Cancel',
  'close': 'Close',
  'back': 'Back',
  'undo': 'Undo',
  'more': 'More',
  'refresh': 'Refresh',

  // Sign-in
  'signInTitle': 'Sign in',
  'signInSubtitle': 'Use your noemt account to open your mail.',
  'email': 'Email',
  'password': 'Password',
  'showPassword': 'Show password',
  'hidePassword': 'Hide password',
  'signIn': 'Sign in',
  'twoFactorTitle': '2-step verification',
  'twoFactorSubtitle':
      'Enter the 6-digit code from your authenticator app or a recovery code.',
  'twoFactorCode': 'Verification code',
  'verify': 'Verify',
  'useOtherAccount': 'Use a different account',
  'errEmailPassword': 'Enter your email address and password.',
  'errCodeRequired': 'Enter the verification code.',
  'errSignInFailed': 'Sign-in failed ({status}).',
  'errSessionNotCreated':
      'Signed in, but no session was returned. Please try again.',
  'err2faFailed': 'Invalid verification code. Try again.',
  'err2faExpired': 'The verification step expired. Please sign in again.',
  'errNetwork': 'No connection to noemt.dev. Check your internet connection.',
  'sessionExpired': 'Your session has ended. Please sign in again.',

  // Navigation
  'navMail': 'Mail',
  'navCalendar': 'Calendar',
  'navAccount': 'Account',
  'folders': 'Folders',
  'openFolders': 'Show folders',
  'mailboxAccount': 'Mailbox',

  // Folders
  'folderInbox': 'Inbox',
  'folderDrafts': 'Drafts',
  'folderSent': 'Sent',
  'folderArchive': 'Archive',
  'folderJunk': 'Spam',
  'folderTrash': 'Trash',

  // Message list
  'search': 'Search',
  'searchHint': 'Search in {folder}',
  'closeSearch': 'Close search',
  'searchResults': 'Results for "{query}"',
  'searchEmpty': 'No messages match "{query}".',
  'searchMinChars': 'Type at least two characters.',
  'loading': 'Loading…',
  'emptyFolder': 'Messages you move here will show up in this list.',
  'emptyUnread': 'You have read everything in {folder}.',
  'filterUnread': 'Unread only',
  'errLoadMessages': 'Could not load messages.',
  'errLoadFolders': 'Could not load folders.',
  'noSubject': '(no subject)',
  'unknownSender': '(unknown sender)',
  'me': 'me',
  'compose': 'Compose',
  'selectMessage': 'Select a message to read',
  'attachmentIndicator': 'Has attachments',
  'starred': 'Starred',
  'unread': 'Unread',

  // Actions
  'reply': 'Reply',
  'replyAll': 'Reply all',
  'forward': 'Forward',
  'archive': 'Archive',
  'delete': 'Delete',
  'deleteForever': 'Delete forever',
  'moveTo': 'Move to…',
  'markRead': 'Mark as read',
  'markUnread': 'Mark as unread',
  'star': 'Star',
  'unstar': 'Remove star',
  'archived': 'Archived',
  'movedToTrash': 'Moved to Trash',
  'deletedForever': 'Deleted forever',
  'movedTo': 'Moved to {folder}',
  'markedUnread': 'Marked as unread',
  'errAction': 'That did not work: {error}',

  // Reader
  'from': 'From',
  'to': 'To',
  'cc': 'Cc',
  'bcc': 'Bcc',
  'date': 'Date',
  'details': 'Details',
  'hideDetails': 'Hide details',
  'errLoadMessage': 'Could not open this message.',
  'emptyBody': 'This message has no text.',
  'imagesBlocked': 'External images are hidden to protect your privacy.',
  'showImages': 'Show images',
  'attachments': 'Attachments',
  'open': 'Open',
  'saveToDocs': 'Save to Docs',
  'savingToDocs': 'Saving to Docs…',
  'savedToDocs': '{name} saved to Docs',
  'errSaveToDocs': 'Could not save {name} to Docs: {error}',
  'downloading': 'Downloading {name}…',
  'errDownload': 'Could not download {name}: {error}',
  'errOpenFile': 'No app found to open {name}.',
  'errOpenLink': 'Could not open the link.',

  // Compose
  'newMessage': 'New message',
  'send': 'Send',
  'sending': 'Sending…',
  'fromAccount': 'From',
  'subject': 'Subject',
  'message': 'Message',
  'showCcBcc': 'Add Cc/Bcc',
  'addAttachment': 'Attach file',
  'removeAttachment': 'Remove {name}',
  'errToRequired': 'Add at least one recipient.',
  'errToInvalid': 'Check the recipient addresses.',
  'errSubjectRequired': 'Add a subject.',
  'errAttachmentsTooLarge': 'Attachments are larger than 25 MB in total.',
  'errPickFile': 'Could not attach the file.',
  'messageSent': 'Message sent',
  'sentCopyWarning': 'Message sent, but no copy was saved in Sent.',
  'errSend': 'Could not send: {error}',
  'discardTitle': 'Discard this message?',
  'discardBody': 'Your changes will be lost.',
  'discard': 'Discard',
  'keepEditing': 'Keep editing',
  'replyQuote': 'On {date}, {sender} wrote:',
  'forwardHeader': '---------- Forwarded message ----------',

  // Calendar
  'calendarTitle': 'Calendar',
  'calendarEmpty': 'Add an event to see it here.',
  'errLoadCalendar': 'Could not load the calendar.',
  'today': 'Today',
  'tomorrow': 'Tomorrow',
  'allDay': 'All day',
  'location': 'Location',
  'showPast': 'Show past events',
  'hidePast': 'Hide past events',

  // Account
  'accountTitle': 'Account',
  'signedInAs': 'Signed in as',
  'language': 'Language',
  'languageName': 'English',
  'languageHint': 'The language follows your noemt account settings.',
  'mailboxes': 'Mailboxes',
  'signOut': 'Sign out',
  'signOutConfirm': 'Sign out of noTV Mail on this device?',
  'offline': 'Offline: showing what could be loaded.',

  // Notifications
  'notifChannel': 'New mail',
  'notifChannelDesc': 'New incoming mail and VIP alerts',
  'yesterday': 'Yesterday',
  'swipeToggleRead': 'Read / unread',
  'deleteConfirm': 'Move this message to Trash?',
  'deleteForeverConfirm': 'Delete this message forever?',
  'showAll': 'Show all',
  'calendarEmptyTitle': 'No upcoming events',
  'replyToLabel': 'Reply-To',
  'ccBccShort': 'Cc/Bcc',
  'composeBodyHint': 'Write your message',

  // Redesign
  'filterAll': 'All',
  'searchEmptyTitle': 'No matches',
  'emptyFolderTitle': '{folder} is empty',
  'messageCount': '{count} messages',
  'messageCountOne': '1 message',
  'groupThisWeek': 'This week',
  'groupThisYear': 'Earlier this year',
  'groupOlder': 'Older',
  'toRecipients': 'to {names}',
  'noUnreadTitle': 'No unread messages',
  'emptyInbox': 'New mail will appear here.',
  'unreadCount': '{count} unread',
  'attachmentsSummary': '{count} attachments, {size}',
};

const Map<String, String> kStringsDe = {
  'appTitle': 'noTV Mail',
  'loadMore': 'Weitere laden',
  'newEvent': 'Neuer Termin',
  'editEvent': 'Termin bearbeiten',
  'save': 'Speichern',
  'eventTitle': 'Titel',
  'start': 'Beginn',
  'end': 'Ende',
  'eventInvalid': 'Gib einen Titel und ein Ende nach dem Beginn ein.',
  'deleteEventConfirm': 'Diesen Termin löschen?',
  'retry': 'Erneut versuchen',
  'cancel': 'Abbrechen',
  'close': 'Schließen',
  'back': 'Zurück',
  'undo': 'Rückgängig',
  'more': 'Mehr',
  'refresh': 'Aktualisieren',

  'signInTitle': 'Anmelden',
  'signInSubtitle':
      'Melde dich mit deinem noemt-Konto an, um deine E-Mails zu öffnen.',
  'email': 'E-Mail',
  'password': 'Passwort',
  'showPassword': 'Passwort anzeigen',
  'hidePassword': 'Passwort verbergen',
  'signIn': 'Anmelden',
  'twoFactorTitle': 'Bestätigung in zwei Schritten',
  'twoFactorSubtitle': 'Gib den 6-stelligen Code aus deiner Authenticator-App oder einen Wiederherstellungscode ein.',
  'twoFactorCode': 'Bestätigungscode',
  'verify': 'Bestätigen',
  'useOtherAccount': 'Anderes Konto verwenden',
  'errEmailPassword': 'Gib deine E-Mail-Adresse und dein Passwort ein.',
  'errCodeRequired': 'Gib den Bestätigungscode ein.',
  'errSignInFailed': 'Anmeldung fehlgeschlagen ({status}).',
  'errSessionNotCreated': 'Angemeldet, aber es wurde keine Sitzung zurückgegeben. Bitte versuche es erneut.',
  'err2faFailed': 'Ungültiger Bestätigungscode. Bitte erneut versuchen.',
  'err2faExpired':
      'Der Bestätigungsschritt ist abgelaufen. Bitte melde dich erneut an.',
  'errNetwork':
      'Keine Verbindung zu noemt.dev. Prüfe deine Internetverbindung.',
  'sessionExpired': 'Deine Sitzung ist abgelaufen. Bitte melde dich erneut an.',

  'navMail': 'E-Mail',
  'navCalendar': 'Kalender',
  'navAccount': 'Konto',
  'folders': 'Ordner',
  'openFolders': 'Ordner anzeigen',
  'mailboxAccount': 'Postfach',

  'folderInbox': 'Posteingang',
  'folderDrafts': 'Entwürfe',
  'folderSent': 'Gesendet',
  'folderArchive': 'Archiv',
  'folderJunk': 'Spam',
  'folderTrash': 'Papierkorb',

  'search': 'Suchen',
  'searchHint': 'In {folder} suchen',
  'closeSearch': 'Suche schließen',
  'searchResults': 'Ergebnisse für „{query}“',
  'searchEmpty': 'Keine Nachrichten zu „{query}“ gefunden.',
  'searchMinChars': 'Gib mindestens zwei Zeichen ein.',
  'loading': 'Wird geladen…',
  'emptyFolder':
      'Nachrichten, die du hierher verschiebst, erscheinen in dieser Liste.',
  'emptyUnread': 'Du hast alles in {folder} gelesen.',
  'filterUnread': 'Nur ungelesene',
  'errLoadMessages': 'Nachrichten konnten nicht geladen werden.',
  'errLoadFolders': 'Ordner konnten nicht geladen werden.',
  'noSubject': '(kein Betreff)',
  'unknownSender': '(unbekannter Absender)',
  'me': 'ich',
  'compose': 'Schreiben',
  'selectMessage': 'Wähle eine Nachricht zum Lesen aus',
  'attachmentIndicator': 'Mit Anhängen',
  'starred': 'Markiert',
  'unread': 'Ungelesen',

  'reply': 'Antworten',
  'replyAll': 'Allen antworten',
  'forward': 'Weiterleiten',
  'archive': 'Archivieren',
  'delete': 'Löschen',
  'deleteForever': 'Endgültig löschen',
  'moveTo': 'Verschieben nach…',
  'markRead': 'Als gelesen markieren',
  'markUnread': 'Als ungelesen markieren',
  'star': 'Markieren',
  'unstar': 'Markierung entfernen',
  'archived': 'Archiviert',
  'movedToTrash': 'In den Papierkorb verschoben',
  'deletedForever': 'Endgültig gelöscht',
  'movedTo': 'Nach {folder} verschoben',
  'markedUnread': 'Als ungelesen markiert',
  'errAction': 'Das hat nicht geklappt: {error}',

  'from': 'Von',
  'to': 'An',
  'cc': 'Cc',
  'bcc': 'Bcc',
  'date': 'Datum',
  'details': 'Details',
  'hideDetails': 'Details ausblenden',
  'errLoadMessage': 'Diese Nachricht konnte nicht geöffnet werden.',
  'emptyBody': 'Diese Nachricht enthält keinen Text.',
  'imagesBlocked':
      'Externe Bilder werden zum Schutz deiner Privatsphäre ausgeblendet.',
  'showImages': 'Bilder anzeigen',
  'attachments': 'Anhänge',
  'open': 'Öffnen',
  'saveToDocs': 'In Docs speichern',
  'savingToDocs': 'Wird in Docs gespeichert…',
  'savedToDocs': '{name} in Docs gespeichert',
  'errSaveToDocs': '{name} konnte nicht in Docs gespeichert werden: {error}',
  'downloading': '{name} wird heruntergeladen…',
  'errDownload': '{name} konnte nicht heruntergeladen werden: {error}',
  'errOpenFile': 'Keine App zum Öffnen von {name} gefunden.',
  'errOpenLink': 'Der Link konnte nicht geöffnet werden.',

  'newMessage': 'Neue Nachricht',
  'send': 'Senden',
  'sending': 'Wird gesendet…',
  'fromAccount': 'Von',
  'subject': 'Betreff',
  'message': 'Nachricht',
  'showCcBcc': 'Cc/Bcc hinzufügen',
  'addAttachment': 'Datei anhängen',
  'removeAttachment': '{name} entfernen',
  'errToRequired': 'Füge mindestens einen Empfänger hinzu.',
  'errToInvalid': 'Prüfe die Empfängeradressen.',
  'errSubjectRequired': 'Gib einen Betreff ein.',
  'errAttachmentsTooLarge': 'Die Anhänge sind zusammen größer als 25 MB.',
  'errPickFile': 'Die Datei konnte nicht angehängt werden.',
  'messageSent': 'Nachricht gesendet',
  'sentCopyWarning':
      'Nachricht gesendet, aber keine Kopie unter „Gesendet“ gespeichert.',
  'errSend': 'Senden fehlgeschlagen: {error}',
  'discardTitle': 'Nachricht verwerfen?',
  'discardBody': 'Deine Änderungen gehen verloren.',
  'discard': 'Verwerfen',
  'keepEditing': 'Weiter bearbeiten',
  'replyQuote': 'Am {date} schrieb {sender}:',
  'forwardHeader': '---------- Weitergeleitete Nachricht ----------',

  'calendarTitle': 'Kalender',
  'calendarEmpty': 'Füge einen Termin hinzu, um ihn hier zu sehen.',
  'errLoadCalendar': 'Der Kalender konnte nicht geladen werden.',
  'today': 'Heute',
  'tomorrow': 'Morgen',
  'allDay': 'Ganztägig',
  'location': 'Ort',
  'showPast': 'Vergangene Termine anzeigen',
  'hidePast': 'Vergangene Termine ausblenden',

  'accountTitle': 'Konto',
  'signedInAs': 'Angemeldet als',
  'language': 'Sprache',
  'languageName': 'Deutsch',
  'languageHint': 'Die Sprache folgt den Einstellungen deines noemt-Kontos.',
  'mailboxes': 'Postfächer',
  'signOut': 'Abmelden',
  'signOutConfirm': 'Auf diesem Gerät von noTV Mail abmelden?',
  'offline': 'Offline: Es wird angezeigt, was geladen werden konnte.',

  'notifChannel': 'Neue E-Mails',
  'notifChannelDesc': 'Neue eingehende E-Mails und VIP-Hinweise',
  'yesterday': 'Gestern',
  'swipeToggleRead': 'Gelesen / ungelesen',
  'deleteConfirm': 'Diese Nachricht in den Papierkorb verschieben?',
  'deleteForeverConfirm': 'Diese Nachricht endgültig löschen?',
  'showAll': 'Alle anzeigen',
  'calendarEmptyTitle': 'Keine anstehenden Termine',
  'replyToLabel': 'Antwort an',
  'ccBccShort': 'Cc/Bcc',
  'composeBodyHint': 'Nachricht schreiben',

  'filterAll': 'Alle',
  'searchEmptyTitle': 'Keine Treffer',
  'emptyFolderTitle': '{folder} ist leer',
  'messageCount': '{count} Nachrichten',
  'messageCountOne': '1 Nachricht',
  'groupThisWeek': 'Diese Woche',
  'groupThisYear': 'Früher in diesem Jahr',
  'groupOlder': 'Älter',
  'toRecipients': 'an {names}',
  'noUnreadTitle': 'Keine ungelesenen Nachrichten',
  'emptyInbox': 'Neue E-Mails erscheinen hier.',
  'unreadCount': '{count} ungelesen',
  'attachmentsSummary': '{count} Anhänge, {size}',
};
