part of 'model_connection_page.dart';

/// Compare the live editor with its accepted snapshot. Switching providers never
/// carries an API key. Only the visible provider is written on save.
extension _ConnectionDraft on _ModelConnectionPageState {
  ProviderDescriptor get _descriptor => ProviderCatalog.of(_product);
  bool get _fieldsEnabled => !_busy || _cancellation != null;
  bool get _endpointUnchanged {
    final saved = _account?.profile;
    return saved != null &&
        saved.product == _product &&
        saved.region == _region &&
        (saved.baseUrl ?? '') ==
            (_descriptor.needsBaseUrl ? _baseUrl.text.trim() : '');
  }

  bool get _canFetch {
    final validEndpoint =
        !_descriptor.needsBaseUrl ||
        ModelProfile.isValidCustomBaseUrl(_baseUrl.text.trim());
    return validEndpoint &&
        _loaded &&
        (_key.text.trim().isNotEmpty ||
            (_account?.hasCredential == true && _endpointUnchanged));
  }

  bool get _canTest => _canFetch && _model.text.trim().isNotEmpty;

  ModelProfile _draft() => ModelProfile(
    model: _model.text.trim(),
    product: _product,
    region: _region,
    disableThinking: _account?.profile.disableThinking ?? true,
    baseUrl: _descriptor.needsBaseUrl ? _baseUrl.text.trim() : null,
  );

  bool get _canSave =>
      !_busy && !_loading && !_needsReload && _canTest && _dirty;
  bool get _saving => _busy && _cancellation == null;
  ModelDisplay get _display =>
      ModelDisplay(name: _providerName.text, icons: _icons);

  String _initialModel(ProviderKind product) =>
      _account?.profile.product == product
      ? _account!.profile.model
      : ProviderCatalog.of(product).models.firstOrNull?.id ?? '';

  ProviderRegion _initialRegion(ProviderKind product) =>
      _account?.profile.product == product
      ? _account!.profile.region
      : ProviderRegion.china;

  bool get _customChanged =>
      _baseUrl.text.trim() != (_account?.profile.baseUrl ?? '') ||
      !_display.matches(_account?.display ?? const ModelDisplay.empty());

  bool get _dirty =>
      _loaded &&
      (_key.text.isNotEmpty ||
          _product != (_account?.profile.product ?? ProviderKind.kimiCode) ||
          _region != _initialRegion(_product) ||
          _model.text.trim() != _initialModel(_product) ||
          (_product == ProviderKind.custom && _customChanged));

  bool _hasDraft() {
    if (!_loaded) return false;
    if (_dirty || _customChanged) return true;
    return _drafts.entries.any(
      (entry) =>
          entry.value.model.trim() != _initialModel(entry.key) ||
          entry.value.region != _initialRegion(entry.key),
    );
  }
}
