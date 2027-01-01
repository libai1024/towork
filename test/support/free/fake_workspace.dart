import 'dart:async';

import 'package:towork/domain/settings/local_profile.dart';
import 'package:towork/domain/settings/app_preferences.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';

/// Read-only fixture for profile/bootstrap tests; mutations are deliberately not simulated.
class EmptyWorkspaceStore implements WorkspaceCommandStore {
  @override
  Future<WorkspaceSnapshot> load() async => WorkspaceSnapshot([]);
  @override
  Stream<WorkspaceSnapshot> watch() => Stream.value(WorkspaceSnapshot([]));
  @override
  Future<WorkspaceReceipt> execute(WorkspaceCommand command) =>
      throw UnimplementedError();
  @override
  Future<WorkspaceReceipt> undo(
    String changesetId, {
    required String operationId,
  }) => throw UnimplementedError();
}

class FixturePreferencesStore implements AppPreferencesStore {
  AppPreferences value = const AppPreferences(version: 1);
  @override
  Future<AppPreferences> loadOrCreate({
    String legacyInputMode = 'voice',
  }) async => value;
  @override
  Future<AppPreferences> update(
    Map<String, Object?> changes, {
    required int expectedVersion,
  }) async => value = value.patch(changes, nextVersion: value.version + 1);
}

class FixtureProfileStore implements LocalProfileStore {
  LocalProfile profile = LocalProfile(
    id: 'stable-fixture-id',
    nickname: '原用户名',
    version: 1,
    createdAt: DateTime.utc(2026, 9, 23),
  );
  bool fail = false;
  Completer<void>? pending;
  @override
  Future<LocalProfile> loadOrCreateProfile() async {
    if (fail) throw const ProfileFailure(ProfileFailureCode.storage);
    return profile;
  }

  @override
  Future<LocalProfile> renameProfile(
    String name, {
    required int expectedVersion,
  }) async {
    await pending?.future;
    if (fail) throw const ProfileFailure(ProfileFailureCode.storage);
    if (expectedVersion != profile.version) {
      throw const ProfileFailure(ProfileFailureCode.conflict);
    }
    profile = LocalProfile(
      id: profile.id,
      nickname: normalizeNickname(name),
      version: profile.version + 1,
      createdAt: profile.createdAt,
    );
    return profile;
  }
}
