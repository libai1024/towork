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

class RowImageSources extends ConsumerWidget {
  const RowImageSources({super.key, required this.rowId});
  final String rowId;
  @override
  Widget build(BuildContext context, WidgetRef ref) => TextButton.icon(
    icon: const Icon(LucideIcons.image),
    label: Text(context.strings.viewSourceImage),
    onPressed: () async {
      try {
        final store = await ref.read(attachmentStoreProvider.future);
        final sources = await store.sourcesForRow(rowId);
        if (!context.mounted) return;
        if (sources.isEmpty) {
          AppToast.show(
            context,
            message: context.strings.thisRecordHasNoLinkedSourceImage,
          );
          return;
        }
        await showModalBottomSheet<void>(
          context: context,
          builder: (sheetContext) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final source in sources)
                  ListTile(
                    title: Text(source.displayName),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      unawaited(showLocalImage(context, ref, source));
                    },
                  ),
              ],
            ),
          ),
        );
      } catch (error) {
        if (context.mounted) {
          AppToast.show(context, message: imageFailureMessage(error));
        }
      }
    },
  );
}
