class Env {
  const Env._();

  /// Set to `false` when connecting to a live backend.
  static const bool useMockApi = true;

  static const String apiUrl = 'https://lokabestari.live/api';
  static const String storageUrl = 'https://storage.ciptakode.biz.id';

  static const String mainUrl = 'https://ciptakode.biz.id/api';
  static const String secondaryStorageUrl = 'https://ciptakode.biz.id/toefl';
  static const String userUrl = 'https://user.ciptakode.biz.id/api';
  static const String simulationUrl = 'https://simulation.ciptakode.biz.id/api';
  static const String gameUrl = 'https://game.ciptakode.biz.id/api';
}
