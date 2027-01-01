import '../models/models.dart';
import 'list_store.dart';

/// Local demo scenarios; no remote quota is consumed.
enum QuotaDemo { normal, high, limited, empty }

abstract class QuotaStore extends ValueStore<QuotaState> {
  QuotaStore(super.state);
  QuotaDemo get demo;
  void applyDemo(QuotaDemo demo);
  void dismissLimitEvent();
}
