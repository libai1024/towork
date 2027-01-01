part of 'categories_page.dart';

mixin _CategoryDrag
    on ConsumerState<CategoriesPage>, CategoryReordering<CategoriesPage> {
  final Map<String, BuildContext> _rowContexts = {};
  bool _sortMode = false;
  @override
  bool get sortingCategories => _sortMode;
  WorkspaceUiCommands get _categoryActions;

  // 拖拽状态
  String? _draggingId;
  _DropIntent? _dropIntent;
  bool _illegalHover = false;
  String? _illegalAnchorId;
  Timer? _dwellTimer;
  String? _dwellRowId;

  @override
  void dispose() {
    _dwellTimer?.cancel();
    super.dispose();
  }

  void _exitSortMode() {
    _cancelDwell();
    _rowContexts.clear();
    setState(() {
      _sortMode = false;
      _draggingId = null;
      _dropIntent = null;
      _illegalHover = false;
      _illegalAnchorId = null;
    });
  }

  /// The insertion gap is indexed before removing the source row.
  Widget _gapIndicator(
    AppColors c,
    String? parentId,
    int index,
    double indent,
  ) {
    final intent = _dropIntent;
    final active =
        intent != null &&
        !intent.isDemote &&
        intent.parentId == parentId &&
        intent.index == index;
    if (!active) return const SizedBox.shrink();
    return Container(
      height: 2,
      margin: EdgeInsets.only(left: indent, right: 16),
      decoration: BoxDecoration(color: c.brand, borderRadius: AppRadii.brFull),
    );
  }

  Widget _buildSortHint(AppColors c) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
    child: Column(
      children: [
        Text(
          context.strings.categoryMoveHint,
          style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
        ),
        if (!MediaQuery.accessibleNavigationOf(context)) ...[
          const SizedBox(height: 4),
          Text(
            context.strings.dropOntoATopLevelRowTo,
            style: AppTextStyles.caption.copyWith(color: c.labelTertiary),
          ),
        ],
      ],
    ),
  );

  // ---------------------------------------------------------------------------
  // 拖拽（排序模式，04 §5.6）
  // ---------------------------------------------------------------------------

  void _enterSortMode() {
    HapticFeedback.mediumImpact();
    setState(() => _sortMode = true);
  }

  /// 行体即落点热区：上 30% = 上方间隙，下 30% = 下方间隙，
  /// 一级行中段 40% 悬停 350ms = 降级为其子分类。
  Widget _rowDropTarget(
    Category category, {
    required bool isChild,
    required Widget child,
  }) {
    return DragTarget<Category>(
      key: ValueKey(category.id),
      onWillAcceptWithDetails: (details) => details.data.id != category.id,
      onMove: (details) => _onRowDragMove(category, isChild, details),
      onLeave: (_) => _onRowDragLeave(category),
      onAcceptWithDetails: (details) => _onRowDragAccept(details.data),
      builder: (context, candidateData, rejectedData) {
        _rowContexts[category.id] = context;
        return child;
      },
    );
  }

  void _onRowDragMove(
    Category row,
    bool rowIsChild,
    DragTargetDetails<Category> details,
  ) {
    final box = _rowContexts[row.id]?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final fraction = (box.globalToLocal(details.offset).dy / box.size.height)
        .clamp(0.0, 1.0);
    final payload = details.data;

    if (!rowIsChild && fraction > 0.3 && fraction < 0.7) {
      if (_canDemote(payload, row)) {
        _startDwell(row);
        return;
      }
      _cancelDwell();
      _setDragState(intent: null, illegal: true, illegalAnchor: row.id);
      return;
    }
    _cancelDwell();
    final intent = fraction <= (rowIsChild ? 0.5 : 0.3)
        ? _gapAbove(row)
        : _gapBelow(row);
    if (!_gapLegal(payload, intent.parentId)) {
      _setDragState(intent: null, illegal: true, illegalAnchor: row.id);
      return;
    }
    _setDragState(intent: intent, illegal: false);
  }

  void _onRowDragLeave(Category row) {
    if (_dwellRowId == row.id) _cancelDwell();
    if (_dropIntent?.anchorId == row.id || _illegalAnchorId == row.id) {
      _setDragState(intent: null, illegal: false);
    }
  }

  void _onRowDragAccept(Category? payload) {
    final intent = _dropIntent;
    _cancelDwell();
    setState(() {
      _dropIntent = null;
      _illegalHover = false;
      _illegalAnchorId = null;
    });
    if (intent == null || payload == null) {
      HapticFeedback.heavyImpact();
      AppToast.show(context, message: context.strings.upToTwoCategoryLevels);
      return;
    }
    _applyDrop(payload, intent);
  }

  Future<void> _applyDrop(Category payload, _DropIntent intent) async {
    final parent = intent.demoteTargetId ?? intent.parentId;
    final repo = ref.read(categoryListProvider.notifier);
    final siblings = parent == null ? repo.roots : repo.childrenOf(parent);
    final from = siblings.indexWhere((item) => item.id == payload.id);
    // The highlighted gap includes the dragged item. The store inserts after removal.
    var index = intent.isDemote ? siblings.length : intent.index;
    if (from >= 0 && from < index) index--;
    if (index == from) return;
    final ok = await workspaceUi(
      context,
      () => _categoryActions.moveCategory(payload.id, parent, index),
    );
    if (!mounted || ok == null) return;
    if (ok) {
      if (parent != null) setState(() => expandedCategories.add(parent));
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.heavyImpact();
      AppToast.show(context, message: context.strings.upToTwoCategoryLevels);
    }
  }

  void _onDragEnded() {
    if (!mounted) return;
    _cancelDwell();
    setState(() {
      _draggingId = null;
      _dropIntent = null;
      _illegalHover = false;
      _illegalAnchorId = null;
    });
  }

  /// 350ms 驻留 = 降级落点（04 §5.6）：目标行 inset brand 描边 + brand25 底。
  void _startDwell(Category target) {
    if (_dwellRowId == target.id) return;
    _dwellTimer?.cancel();
    _dwellRowId = target.id;
    _setDragState(intent: null, illegal: false);
    _dwellTimer = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() {
        _dropIntent = _DropIntent.demote(target.id);
        _illegalHover = false;
        _illegalAnchorId = null;
      });
    });
  }

  void _cancelDwell() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
    _dwellRowId = null;
  }

  /// 降级合法性：目标必须是一级，且被拖分类不含子分类（严格两级）。
  bool _canDemote(Category payload, Category targetRoot) {
    if (payload.id == targetRoot.id) return false;
    final repo = ref.read(categoryListProvider.notifier);
    return repo.subtreeIds(payload.id).length == 1;
  }

  /// 间隙合法性：子级间隙不接受「含子分类的一级分类」（会产生第三级）。
  bool _gapLegal(Category payload, String? parentId) {
    if (parentId == null) return true;
    if (parentId == payload.id) return false;
    if (payload.parentId != null) return true;
    final repo = ref.read(categoryListProvider.notifier);
    return repo.subtreeIds(payload.id).length == 1;
  }

  _DropIntent _gapAbove(Category row) {
    final repo = ref.read(categoryListProvider.notifier);
    final siblings = row.parentId == null
        ? repo.roots
        : repo.childrenOf(row.parentId!);
    final index = siblings.indexWhere((e) => e.id == row.id);
    return _DropIntent.gap(
      anchorId: row.id,
      parentId: row.parentId,
      index: index < 0 ? 0 : index,
    );
  }

  _DropIntent _gapBelow(Category row) {
    final repo = ref.read(categoryListProvider.notifier);
    // 展开的一级行下方间隙 = 其子分类列表首位。
    if (row.parentId == null && expandedCategories.contains(row.id)) {
      final kids = repo.childrenOf(row.id);
      if (kids.isNotEmpty) {
        return _DropIntent.gap(anchorId: row.id, parentId: row.id, index: 0);
      }
    }
    final siblings = row.parentId == null
        ? repo.roots
        : repo.childrenOf(row.parentId!);
    final index = siblings.indexWhere((e) => e.id == row.id);
    return _DropIntent.gap(
      anchorId: row.id,
      parentId: row.parentId,
      index: index < 0 ? 1 : index + 1,
    );
  }

  void _setDragState({
    _DropIntent? intent,
    required bool illegal,
    String? illegalAnchor,
  }) {
    final same =
        (_dropIntent == null && intent == null ||
            _dropIntent?.sameAs(intent) == true) &&
        _illegalHover == illegal;
    if (same) return;
    setState(() {
      _dropIntent = intent;
      _illegalHover = illegal;
      _illegalAnchorId = illegal ? illegalAnchor : null;
    });
  }
}
