import 'package:towork/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ai/model_failure_text.dart';
import '../../../core/ai/brand_logos.dart';
import '../../../core/ai/model_identity.dart';
import '../../../core/widgets/workspace_nav_bar.dart';
import '../../../domain/ai/model_gateway.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_text_styles.dart';
import 'model_action_button.dart';
import 'settings_shared.dart';

class ModelDirectorySheet extends StatefulWidget {
  const ModelDirectorySheet({
    super.key,
    required this.load,
    required this.current,
    required this.product,
    this.icons = const {},
    this.cached,
    required this.onLoaded,
  });
  final Future<List<String>> Function(ModelCancellation) load;
  final List<String>? cached;
  final ValueChanged<List<String>> onLoaded;
  final String current;
  final ProviderKind product;
  final Map<String, String> icons;

  @override
  State<ModelDirectorySheet> createState() => _ModelDirectorySheetState();
}

class _ModelDirectorySheetState extends State<ModelDirectorySheet> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  List<({String id, String search})> _items = const [];
  List<String> _matches = const [];
  String? _error;
  ModelCancellation? _request;
  @override
  void initState() {
    super.initState();
    if (widget.cached == null) {
      _fetch();
    } else {
      _accept(widget.cached!);
    }
  }

  void _accept(List<String> ids) {
    _items = [for (final id in ids) (id: id, search: id.toLowerCase())];
    _filter();
  }

  void _filter() {
    final query = _search.text.trim().toLowerCase();
    _matches = [
      for (final item in _items)
        if (query.isEmpty || item.search.contains(query)) item.id,
    ];
    if (_scroll.hasClients && _scroll.offset != 0) _scroll.jumpTo(0);
  }

  Future<void> _fetch() async {
    if (_request != null) return;
    final request = ModelCancellation();
    setState(() {
      _request = request;
      _error = null;
    });
    try {
      final items = await widget.load(request);
      if (!mounted || request.isCancelled) return;
      widget.onLoaded(items);
      setState(() => _accept(items));
    } catch (error) {
      if (!mounted || request.isCancelled) return;
      setState(
        () => _error =
            error is ModelFailure &&
                (error.statusCode == 404 || error.statusCode == 405)
            ? context.strings.thisApiDoesntListModelsEnterA
            : describeModelSettingsError(error),
      );
    } finally {
      if (mounted) setState(() => _request = null);
    }
  }

  @override
  void dispose() {
    _request?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status =
        _error ??
        (_request != null
            ? context.strings.fetchingModels
            : _matches.isEmpty
            ? (_search.text.trim().isEmpty
                  ? context.strings.noAvailableModels
                  : context.strings.noMatchingModels)
            : null);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 340),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 10, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ListView.builder(
                controller: _scroll,
                padding: EdgeInsets.zero,
                shrinkWrap: _matches.length < 7,
                itemCount: _matches.length + (status == null ? 0 : 1),
                itemBuilder: (context, index) {
                  if (status != null && index == 0) {
                    return Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          status,
                          style: AppTextStyles.footnote.copyWith(
                            color: AppColors.of(context).labelSecondary,
                          ),
                        ),
                      ),
                    );
                  }
                  final id = _matches[status == null ? index : index - 1];
                  return SheetOptionRow(
                    title: id,
                    semanticValue: widget.product == ProviderKind.custom
                        ? modelIconValue(context.strings, id, widget.icons)
                        : null,
                    leading: BrandLogo(
                      brand: modelBrand(widget.product, id, widget.icons),
                    ),
                    selected: id == widget.current,
                    onTap: () => Navigator.of(context).pop(id),
                  );
                },
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: WorkspaceSearchField(
                    controller: _search,
                    literal: true,
                    hint: context.strings.searchModels,
                    onChanged: (_) => setState(_filter),
                    onClear: () => setState(() {
                      _search.clear();
                      _filter();
                    }),
                  ),
                ),
                ModelActionButton(
                  label: context.strings.refreshModelList,
                  icon: LucideIcons.refreshCw,
                  onPressed: _request == null ? _fetch : null,
                  loading: _request != null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
