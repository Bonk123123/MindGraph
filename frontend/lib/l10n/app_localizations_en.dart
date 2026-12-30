// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'MindGraph';

  @override
  String get signIn => 'Sign in';

  @override
  String get register => 'Register';

  @override
  String get signOut => 'Sign out';

  @override
  String get username => 'Username';

  @override
  String get invalidUsername => 'Enter a username of 1–80 characters.';

  @override
  String get invalidRegistrationPassword =>
      'Use at least 8 characters and at most 72 UTF-8 bytes.';

  @override
  String get duplicateEmail => 'This email is already registered.';

  @override
  String get registrationFailed => 'Could not register. Try again.';

  @override
  String get signOutFailed => 'Could not complete sign-out.';

  @override
  String get loading => 'Loading…';

  @override
  String get openThought => 'Open thought';

  @override
  String get openCluster => 'Open cluster';

  @override
  String get mapTab => 'Map';

  @override
  String get entriesTab => 'Entries';

  @override
  String get draftHint => 'What’s on your mind?';

  @override
  String get sendEntry => 'Send entry';

  @override
  String get processingEntry => 'Processing your entry…';

  @override
  String get savedEntry => 'Entry saved';

  @override
  String get checkCredentials => 'Check your email and password.';
}
