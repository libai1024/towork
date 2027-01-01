import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';

import '../../../core/widgets/app_sheet.dart';
import '../../../core/ai/model_identity.dart';
import '../../../core/ai/brand_logos.dart';
import '../../../domain/ai/model_gateway.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'model_directory_sheet.dart';
import 'model_icon_picker.dart';
import 'model_action_button.dart';
import 'settings_input_field.dart';
import 'settings_shared.dart';

class ModelNameField extends StatefulWidget {
  const ModelNameField({
    super.key,
    required this.descriptor,
    required this.controller,
    required this.enabled,
    required this.onChanged,
    required this.load,
    this.onBrowse,
    required this.credentialsRevision,
    required this.icons,
    required this.onIconChanged,
  });
  final ProviderDescriptor descriptor;
  final TextEditingController controller;
  final bool enabled;
  final int credentialsRevision;
  final Map<String, String> icons;
  final void Function(String, String?) onIconChanged;
  final Future<List<String>> Function(ModelCancellation)? load;
  final VoidCallback onChanged;
  final VoidCallback? onBrowse;
  @override
  State<ModelNameField> createState() => _ModelNameFieldState();
}

class _ModelNameFieldState extends State<ModelNameField> {
  late bool _custom = widget.descriptor.preset(widget.controller.text) == null;

  List<String>? _cached;
  @override
  void didUpdateWidget(ModelNameField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.credentialsRevision != widget.credentialsRevision) {
      _cached = null;
    }
  }

  Future<void> _browse() async {
    final load = widget.load;
    if (!widget.enabled || load == null) return;
    widget.onBrowse?.call();
    final revision = widget.credentialsRevision;
    final choice = await AppSheet.show<String>(
      context,
      title: context.strings.availableModels,
      compactForKeyboard: true,
      child: ModelDirectorySheet(
        product: widget.descriptor.kind,
        icons: widget.icons,
        load: load,
        cached: _cached,
        current: widget.controller.text.trim(),
        onLoaded: (items) {
          if (mounted && revision == widget.credentialsRevision) {
            setState(() => _cached = items);
          }
        },
      ),
    );
    if (!mounted ||
        !widget.enabled ||
        choice == null ||
        revision != widget.credentialsRevision) {
      return;
    }
    setState(() => _custom = widget.descriptor.preset(choice) == null);
    if (widget.controller.text == choice) return;
    widget.controller.text = choice;
    widget.onChanged();
  }

  Future<void> _pickIcon() async {
    final id = widget.controller.text.trim();
    final revision = widget.credentialsRevision;
    if (id.isEmpty) return;
    FocusScope.of(context).unfocus();
    final choice = await AppSheet.show<String>(
      context,
      title: context.strings.modelIcon,
      child: ModelIconPicker(model: id, selected: savedBrand(widget.icons[id])),
    );
    if (!mounted ||
        choice == null ||
        !widget.enabled ||
        revision != widget.credentialsRevision ||
        widget.controller.text.trim() != id) {
      return;
    }
    widget.onIconChanged(id, choice.isEmpty ? null : choice);
  }

  Widget _preview() {
    final product = widget.descriptor.kind;
    if (product != ProviderKind.custom) return ProviderLogo(product, size: 14);
    final id = widget.controller.text.trim();
    final brand = modelBrand(product, id, widget.icons);
    return Tooltip(
      message: context.strings.changeModelIcon,
      excludeFromSemantics: true,
      child: IconButton(
        key: const ValueKey('model-icon-picker'),
        onPressed: widget.enabled && id.isNotEmpty ? _pickIcon : null,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        icon: Semantics(
          label: context.strings.changeModelIcon,
          value: brand == AiBrand.compatible
              ? context.strings.genericModelIcon
              : brandLabel(brand),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              BrandLogo(brand: brand, size: 18),
              const SizedBox(width: 2),
              if (id.isNotEmpty) const Icon(LucideIcons.chevronDown, size: 12),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _choose() async {
    final choice = await AppSheet.show<String>(
      context,
      title: context.strings.chooseModel,
      child: Builder(
        builder: (sheet) => SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final preset in widget.descriptor.models)
                SheetOptionRow(
                  title: widget.descriptor.choiceLabel(preset.id),
                  leading: ProviderLogo(widget.descriptor.kind),
                  selected: !_custom && preset.id == widget.controller.text,
                  onTap: () => Navigator.of(sheet).pop(preset.id),
                ),
              SheetOptionRow(
                title: context.strings.customModel,
                selected: _custom,
                onTap: () => Navigator.of(sheet).pop(''),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null || !widget.enabled) return;
    if (choice.isEmpty) {
      if (!_custom) setState(() => _custom = true);
      return;
    }
    setState(() => _custom = false);
    if (widget.controller.text == choice) return;
    widget.controller.text = choice;
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.descriptor.models.isNotEmpty)
              SettingsRow(
                key: const ValueKey('choose-account-model'),
                title: context.strings.model,
                valueLeading: _custom
                    ? null
                    : ProviderLogo(widget.descriptor.kind, size: 14),
                value: _custom
                    ? context.strings.customModel
                    : widget.descriptor.choiceLabel(widget.controller.text),
                showChevron: true,
                enabled: widget.enabled,
                onTap: _choose,
              ),
            if (_custom || widget.descriptor.models.isEmpty)
              SettingsInputField(
                fieldKey: const ValueKey('model-name-input'),
                prefix: _preview(),
                label: context.strings.modelId,
                hint: context.strings.enterModelId,
                controller: widget.controller,
                enabled: widget.enabled,
                maxLength: 120,
                onChanged: (_) => widget.onChanged(),
              ),
          ],
        ),
      ),
      ModelActionButton(
        key: const ValueKey('model-fetch'),
        label: _cached == null
            ? context.strings.fetchModelList
            : context.strings.selectAFetchedModel,
        icon: _cached == null ? LucideIcons.download : LucideIcons.listChecks,
        onPressed: !widget.enabled || widget.load == null ? null : _browse,
      ),
    ],
  );
}
