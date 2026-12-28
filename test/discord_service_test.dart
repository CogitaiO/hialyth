import 'package:discord_rpc/discord_rpc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/data/services/discord_service.dart';

class _FakeRpc extends Fake implements DiscordRPC {
  int startCalls = 0;
  int updateCalls = 0;
  int clearCalls = 0;
  int shutdownCalls = 0;
  bool throwOnStart = false;
  bool throwOnUpdate = false;
  bool throwOnClear = false;
  bool throwOnShutdown = false;

  @override
  void start({bool autoRegister = false}) {
    startCalls++;
    if (throwOnStart) throw StateError('start failed');
  }

  @override
  void updatePresence(DiscordPresence presence) {
    updateCalls++;
    if (throwOnUpdate) throw StateError('update failed');
  }

  @override
  void clearPresence() {
    clearCalls++;
    if (throwOnClear) throw StateError('clear failed');
  }

  @override
  void shutDown() {
    shutdownCalls++;
    if (throwOnShutdown) throw StateError('shutdown failed');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await AppLog.resetForTests();
    await initLogger(fileLogging: false);
  });

  tearDown(AppLog.resetForTests);

  test('unsupported platforms never touch the native Discord client', () async {
    var factories = 0;
    final service = DiscordService(
      supportedPlatform: false,
      rpcFactory: () {
        factories++;
        return _FakeRpc();
      },
    );

    service.updatePresence(title: 'Show', episode: 'Episode 1');
    service.clearPresence();
    service.dispose();

    expect(factories, 0);
  });

  test('native initialization and update failures stay local', () async {
    final rpc = _FakeRpc()
      ..throwOnStart = true
      ..throwOnShutdown = true;
    final service = DiscordService(
      supportedPlatform: true,
      rpcFactory: () => rpc,
    );

    service.updatePresence(title: 'Show', episode: 'Episode 1');
    service.dispose();

    expect(rpc.startCalls, 1);
    expect(rpc.updateCalls, 0);
    await AppLog.flush();
    expect(
      AppLog.recent.map((record) => record.event),
      contains('discord.rpc.init.failed'),
    );
  });

  test('presence update errors are caught and logged', () async {
    final rpc = _FakeRpc()..throwOnUpdate = true;
    final service = DiscordService(
      supportedPlatform: true,
      rpcFactory: () => rpc,
    );

    service.updatePresence(title: 'Show', episode: 'Episode 1');

    expect(rpc.updateCalls, 1);
    await AppLog.flush();
    expect(
      AppLog.recent.map((record) => record.event),
      contains('discord.presence.update.failed'),
    );
  });

  test(
    'disposal catches clear and shutdown failures and can reinitialize',
    () async {
      final clients = <_FakeRpc>[];
      final service = DiscordService(
        supportedPlatform: true,
        rpcFactory: () {
          final rpc = _FakeRpc();
          clients.add(rpc);
          return rpc;
        },
      );

      service.updatePresence(title: 'Show', episode: 'Episode 1');
      expect(clients, hasLength(1));
      final first = clients.single
        ..throwOnClear = true
        ..throwOnShutdown = true;

      expect(service.dispose, returnsNormally);
      expect(first.clearCalls, 1);
      expect(first.shutdownCalls, 1);
      expect(() => service.dispose(), returnsNormally);
      expect(first.shutdownCalls, 1);

      service.updatePresence(title: 'Show', episode: 'Episode 2');
      expect(clients, hasLength(2));
      expect(clients.last.updateCalls, 1);
      await AppLog.flush();
      final events = AppLog.recent.map((record) => record.event);
      expect(events, contains('discord.presence.clear.failed'));
      expect(events, contains('discord.rpc.shutdown.failed'));
    },
  );
}
