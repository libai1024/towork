part of 'local_image_import_page.dart';

Future<void> showLocalImage(
  BuildContext context,
  WidgetRef ref,
  ImageAttachment image,
) async {
  try {
    final store = await ref.read(attachmentStoreProvider.future);
    final bytes = await store.bytes(image.id, original: true);
    if (!context.mounted) return;
    // Bound the decoded raster by the longer edge: a plain cacheWidth on a
    // very tall portrait shot would still decode a huge bitmap.
    final int? cacheWidth, cacheHeight;
    if (image.width >= image.height) {
      cacheWidth = math.min(image.width, 2048);
      cacheHeight = null;
    } else {
      cacheWidth = null;
      cacheHeight = math.min(image.height, 2048);
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (pageContext) => Scaffold(
          backgroundColor: AppColors.of(pageContext).bgGround,
          body: SafeArea(
            child: Column(
              children: [
                WorkspaceNavBar(
                  title: image.displayName,
                  onBack: () => Navigator.pop(pageContext),
                ),
                Expanded(
                  child: Center(
                    child: InteractiveViewer(
                      minScale: 0.5,
                      maxScale: 8,
                      child: Image.memory(
                        bytes,
                        cacheWidth: cacheWidth,
                        cacheHeight: cacheHeight,
                        fit: BoxFit.contain,
                        key: const ValueKey('original-image-view'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  } catch (error) {
    if (context.mounted) {
      AppToast.show(context, message: imageFailureMessage(error));
    }
  }
}

// The receipt log determines whether a row has a source, independently of
// its current values. A new row version invalidates a previously empty result.
final _rowSources = FutureProvider.autoDispose
    .family<List<ImageAttachment>, ({String id, int version})>((
      ref,
      row,
    ) async {
      final store = await ref.watch(attachmentStoreProvider.future);
      return store.sourcesForRow(row.id);
    });

class RowImageSources extends ConsumerWidget {
  const RowImageSources({
    super.key,
    required this.rowId,
    required this.version,
  });
  final String rowId;
  final int version;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _rowSources((id: rowId, version: version));
    final result = ref.watch(provider);
    if (result.hasError) {
      return TextButton.icon(
        icon: const Icon(LucideIcons.refreshCw),
        label: Text(context.strings.viewSourceImage),
        onPressed: () => ref.invalidate(provider),
      );
    }
    final sources = result.valueOrNull;
    if (sources == null || sources.isEmpty) return const SizedBox.shrink();
    return TextButton.icon(
      icon: const Icon(LucideIcons.image),
      label: Text(context.strings.viewSourceImage),
      onPressed: () async {
        final source = sources.length == 1
            ? sources.single
            : await AppSheet.show<ImageAttachment>(
                context,
                title: context.strings.viewSourceImage,
                child: Builder(
                  builder: (sheet) => ListView(
                    shrinkWrap: true,
                    children: [
                      for (final entry in sources)
                        ListTile(
                          title: Text(entry.displayName),
                          onTap: () => AppSheet.finish(sheet, entry),
                        ),
                    ],
                  ),
                ),
              );
        if (source != null && context.mounted) {
          await showLocalImage(context, ref, source);
        }
      },
    );
  }
}
