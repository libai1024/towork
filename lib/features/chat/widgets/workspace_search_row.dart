part of 'workspace_search.dart';

class _SearchResultRow extends StatelessWidget {
  const _SearchResultRow({
    super.key,
    required this.title,
    required this.excerpt,
    required this.metadata,
    required this.desktop,
    required this.onTap,
  });

  final String title;
  final Match? excerpt;
  final List<String> metadata;
  final bool desktop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final secondary = AppTextStyles.footnote.copyWith(
      color: colors.labelSecondary,
    );
    return AppPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        constraints: BoxConstraints(minHeight: desktop ? 44 : 48),
        alignment: Alignment.centerLeft,
        padding: EdgeInsets.symmetric(
          horizontal: 4,
          vertical: metadata.isEmpty ? 6 : 10,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body.copyWith(color: colors.labelPrimary),
            ),
            if (excerpt case final match?) ...[
              const SizedBox(height: 4),
              _preview(match, secondary, colors),
            ],
            if (metadata.isNotEmpty) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 10,
                children: [
                  for (final label in metadata)
                    Text(
                      label,
                      style: AppTextStyles.caption.copyWith(
                        color: colors.labelSecondary,
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _preview(Match match, TextStyle style, AppColors colors) {
    final snippet = searchExcerpt(match);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: snippet.before),
          TextSpan(
            text: snippet.hit,
            style: TextStyle(
              color: colors.labelPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          TextSpan(text: snippet.after),
        ],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}
