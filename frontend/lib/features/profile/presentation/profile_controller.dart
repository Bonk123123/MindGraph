import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/manage_profile.dart';
import '../application/profile_failure.dart';
import '../domain/account_changes.dart';
import '../domain/profile.dart';

enum AccountAction { profile, settings, password, delete }

typedef ProfileState = ({
  AsyncValue<Account?> account,
  AccountAction? action,
  bool submitting,
  ProfileFailure? failure,
  InvalidChange? invalid,
});

final class ProfileController extends StateNotifier<ProfileState> {
  ProfileController(this._profile) : super(_loading) {
    unawaited(_load());
  }

  ProfileController.signedOut(this._profile)
    : super(_idle(const AsyncData(null)));

  final ManageProfile _profile;

  static const ProfileState _loading = (
    account: AsyncLoading(),
    action: null,
    submitting: false,
    failure: null,
    invalid: null,
  );

  Future<void> retry() async {
    if (!mounted || state.account.isLoading || state.account.hasValue) return;
    state = _loading;
    await _load();
  }

  Future<void> _load() async {
    final account = await AsyncValue.guard(_profile.load);
    if (mounted) state = _idle(account);
  }

  static ProfileState _idle(AsyncValue<Account?> account) => (
    account: account,
    action: null,
    submitting: false,
    failure: null,
    invalid: null,
  );

  Future<void> updateProfile(String username, String email) =>
      _submit(AccountAction.profile, (account) async {
        final profile = await _profile.updateProfile(
          account.profile,
          username,
          email,
        );
        return (profile: profile, settings: account.settings);
      });

  Future<void> updateSettings(String language, String timezone) =>
      _submit(AccountAction.settings, (account) async {
        final settings = await _profile.updateSettings(
          account.settings,
          language,
          timezone,
        );
        return (profile: account.profile, settings: settings);
      });

  Future<void> changePassword(String current, String next) =>
      _submit(AccountAction.password, (_) async {
        await _profile.changePassword(current, next);
        return null;
      });

  Future<void> deleteAccount() => _submit(AccountAction.delete, (_) async {
    await _profile.deleteAccount();
    return null;
  });

  Future<void> _submit(
    AccountAction action,
    Future<Account?> Function(Account) operation,
  ) async {
    if (!mounted || state.submitting) return;
    final previous = state.account;
    final account = previous.valueOrNull;
    if (account == null) return;
    state = (
      account: previous,
      action: action,
      submitting: true,
      failure: null,
      invalid: null,
    );
    Account? updated;
    ProfileFailure? failure;
    InvalidChange? invalid;
    try {
      updated = await operation(account);
    } on ProfileFailure catch (error) {
      failure = error;
    } on InvalidChange catch (error) {
      invalid = error;
    }
    if (!mounted) return;
    // A revoked account must stop accepting writes even before navigation.
    final canRetry = invalid != null ||
        (failure != null && failure != ProfileFailure.sessionCleanup);
    state = (
      account: canRetry ? previous : AsyncData(updated),
      action: action,
      submitting: false,
      failure: failure,
      invalid: invalid,
    );
  }
}
