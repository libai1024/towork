import '../l10n/strings.dart';
import '../data/ai/openai_compatible_gateway.dart';
import '../data/platform/apple_distribution.dart';
import '../domain/ai/model_transmission.dart';

Future<void> _allow(String origin, String provider) async {}

AuthorizeModelTransmission get platformModelAuthorization =>
    AppleDistribution.usesStoreDistribution
    ? (origin, provider) => AppleDistribution.authorize(
        origin,
        provider,
        language: strings.localeName,
      )
    : _allow;

OpenAiCompatibleGateway createPlatformModelGateway() =>
    OpenAiCompatibleGateway(authorize: platformModelAuthorization);

/// Ask before committing a new draft. Keep the transport's own check for
/// revocations, model failover and previously saved turns.
AuthorizeModelTransmission? get chatInputAuthorization =>
    AppleDistribution.usesStoreDistribution ? platformModelAuthorization : null;
