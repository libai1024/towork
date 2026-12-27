import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../business_row_search_provider.dart';
import '../providers.dart';

typedef BusinessPageRequest = ({String query, int page});
typedef BusinessPage = ({int total, List<String> ids});

/// SQL performs filtering and offset pagination. A committed workspace change
/// re-reads visible results, including edits from a second Flutter engine.
final businessPanelPageProvider = FutureProvider.autoDispose
    .family<BusinessPage, BusinessPageRequest>((ref, request) async {
      ref.watch(dataTableProvider);
      final source = await ref.watch(businessRowSearchProvider.future);
      if (source == null) throw StateError('Workspace unavailable');
      final query = jsonDecode(request.query) as Map<String, Object?>;
      final result = await source.rows({
        ...query,
        'limit': 5,
      }, displayPage: request.page);
      return (
        total: result['total']! as int,
        ids: [
          for (final row in result['items']! as List)
            (row as Map)['id'] as String,
        ],
      );
    });
