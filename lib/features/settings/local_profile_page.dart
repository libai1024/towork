import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/local_profile_provider.dart';
import '../../app/routes.dart';
import '../../core/widgets/sheet_form_guard.dart';
import '../../domain/settings/local_profile.dart';
import '../../l10n/strings.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import 'widgets/settings_editor_layout.dart';
import 'widgets/settings_input_field.dart';

class LocalProfilePage extends ConsumerStatefulWidget {
  const LocalProfilePage({super.key});
  @override
  ConsumerState<LocalProfilePage> createState() => _LocalProfilePageState();
}

class _LocalProfilePageState extends ConsumerState<LocalProfilePage> {
  final _name = TextEditingController();
  LocalProfileStore? _store;
  LocalProfile? _profile;
  bool _loading = false;
  bool _saving = false;
  String? _feedback;
  bool _needsReload = false;
  bool get _edited =>
      _profile != null && _name.text.trim() != _profile!.editableNickname;
  bool get _canSave => _edited && !_saving && !_loading && !_needsReload;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading || _saving) return;
    setState(() {
      _loading = true;
      _feedback = null;
    });
    try {
      final store = await ref.read(localProfileStoreProvider.future);
      final profile = await store.loadOrCreateProfile();
      if (!mounted) return;
      _store = store;
      _accept(profile);
    } catch (error) {
      if (mounted) {
        ref.invalidate(localProfileStoreProvider);
        setState(() {
          _needsReload = true;
          _feedback = _message(error);
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _accept(LocalProfile profile) {
    ref.read(localProfileSnapshotProvider.notifier).state = profile;
    setState(() {
      _needsReload = false;
      _profile = profile;
      _name.text = profile.editableNickname;
    });
  }

  Future<void> _save() async {
    if (!_canSave) return;
    final projection = ref.read(localProfileSnapshotProvider.notifier);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saving = true;
      _feedback = null;
    });
    try {
      final profile = await _store!.renameProfile(
        _name.text,
        expectedVersion: _profile!.version,
      );
      // Keep other pages consistent even if this page was closed during commit.
      if (projection.mounted) projection.state = profile;
      if (!mounted) return;
      _accept(profile);
      if (Theme.of(context).platform == TargetPlatform.iOS &&
          ModalRoute.of(context)?.isCurrent == true) {
        context.popOrGo(AppRoutes.settings);
        return;
      }
      setState(() => _feedback = context.strings.nameSavedOnThisDevice);
    } catch (error) {
      if (mounted) {
        setState(() {
          _needsReload =
              error is ProfileFailure &&
              error.code == ProfileFailureCode.conflict;
          _feedback = _message(error);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _message(Object error) => switch (error) {
    ProfileFailure(code: ProfileFailureCode.invalidName) =>
      context.strings.useCharactersWithoutLineBreaksOrControl,
    ProfileFailure(code: ProfileFailureCode.conflict) =>
      context.strings.profileChangedReloadBeforeSaving,
    _ => context.strings.couldntReadOrSaveYourLocalProfile,
  };

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SheetFormGuard(
      isSaving: () => _saving,
      hasChanges: () => _edited,
      onClose: () => context.popOrGo(AppRoutes.settings),
      child: Material(
        color: c.bgGround,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: SettingsEditorLayout(
            title: context.strings.profileBuild,
            saveKey: const ValueKey('save-local-profile'),
            saveLabel: context.strings.saveName,
            saving: _saving,
            onSave: _canSave ? _save : null,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            children: [
              if (_loading)
                const Center(child: CircularProgressIndicator.adaptive())
              else if (_profile != null)
                SettingsInputField(
                  fieldKey: const ValueKey('local-nickname-input'),
                  label: context.strings.nameBuild,
                  hint: context.strings.enterAName,
                  controller: _name,
                  enabled: !_saving,
                  maxLength: 40,
                  onChanged: (_) => setState(() {
                    if (!_needsReload) _feedback = null;
                  }),
                  onSubmitted: (_) => _save(),
                ),
              if (_feedback != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _feedback!,
                      style: AppTextStyles.footnote.copyWith(
                        color: c.labelSecondary,
                      ),
                    ),
                  ),
                ),
              if (_needsReload && !_loading)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _load,
                    child: Text(
                      _edited
                          ? context.strings.discardEditsAndReload
                          : context.strings.reloadBuild,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
