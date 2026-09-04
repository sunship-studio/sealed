import 'package:dio/dio.dart';
import 'package:sealed_app/core/log.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateProvider;

import 'package:sealed_app/core/service_locator.dart';
import 'package:sealed_app/features/messaging/message_service.dart';
import 'package:sealed_app/infra/network/indexer_client.dart';
import 'package:sealed_app/infra/network/indexer_service.dart';
import 'package:sealed_app/infra/network/ohttp/ohttp_interceptor.dart';
import 'package:sealed_app/providers/message_provider.dart';
import 'package:sealed_app/providers/runtime_env_provider.dart';

// ============================================================================
// INDEXER SERVICE
// ============================================================================

/// IndexerClient provider (HTTP client for indexer API).
///
/// VPS target: reaches the indexer via OHTTP — relay sees ciphertext+IP, gateway
/// sees plaintext+relay-IP. Localhost target (debug only): talks PLAINTEXT HTTP
/// with OHTTP DISABLED — a relay cannot reach a dev box, and wrapping a local
/// plaintext box in OHTTP is meaningless. Env defaults to the VPS+OHTTP path, so
/// production is unchanged.
final indexerClientProvider = Provider<IndexerClient>((ref) {
  final env = ref.watch(runtimeEnvProvider);
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  if (env.indexerUsesOhttp) {
    // OHTTP interceptor — encapsulates outgoing requests to the relay slug
    // pinned to the VPS gateway. Relay sees ciphertext+client IP; gateway sees
    // plaintext+relay IP.
    dio.interceptors.add(OhttpInterceptor.indexer(env: env));
  }
  // else: localhost debug target — no interceptor, plaintext direct.

  return IndexerClient(baseUrl: env.indexerBaseUrl, dioClient: dio);
});

/// IndexerService provider - manages view key registration, push tokens, WebSocket
final indexerServiceProvider = FutureProvider<IndexerService>((ref) async {
  final keyService = await ref.watch(keyServiceProvider.future);
  final chainWallet = await ref.watch(algorandWalletProvider.future);
  final settings = await ref.watch(appSettingsServiceProvider.future);

  final service = IndexerService(
    indexerClient: ref.watch(indexerClientProvider),
    syncState: ref.watch(syncStateProvider),
    keyService: keyService,
    chainWallet: chainWallet,
    aliasKeyService: ref.watch(aliasKeyServiceProvider),
    appSettings: settings,
  );

  // Indexer connection state is no longer derived from a persistent WebSocket;
  // it surfaces through the registration state and HTTP probe. UI consumers
  // that previously listened on connection status now read indexerStatusProvider
  // directly after registration.

  return service;
});

/// Initialize indexer connection (only if user has opted in via push or sync settings)
final indexerInitializerProvider = FutureProvider<void>((ref) async {
  await ref.watch(appSettingsServiceProvider.future);
  final indexerService = await ref.watch(indexerServiceProvider.future);
  final messageService = await ref.watch(messageServiceProvider.future);

  ref.read(indexerStatusProvider.notifier).state = IndexerStatus.connecting;
  try {
    await indexerService.initializeWithIndexer();
    _wireIndexerCallbacks(ref, indexerService, messageService);
    ref.read(indexerStatusProvider.notifier).state = IndexerStatus.connected;
  } catch (e) {
    Log.d('[IndexerProvider] Failed to initialize indexer: $e');
    ref.read(indexerStatusProvider.notifier).state = IndexerStatus.error;
    // Don't rethrow - indexer failure shouldn't block the app
  }
});

/// Wires MessageService + IndexerService callbacks into Riverpod refresh
/// signals. Pure provider-layer glue — kept out of services so neither has
/// to know about Riverpod or the refresh counter.
void _wireIndexerCallbacks(
  Ref ref,
  IndexerService indexerService,
  MessageService messageService,
) {
  void bumpRefresh() {
    ref.read(messageRefreshCounterProvider.notifier).state++;
  }

  // New direct message → invalidate conversation list + bump per-conversation counter.
  messageService.onNewMessageReceived = (message) {
    Log.d(
      '[IndexerProvider] New message received from ${message.senderWallet}, refreshing UI...',
    );
    ref.invalidate(messagesNotifierProvider);
    bumpRefresh();
  };

  // Alias delta lands in contact_messages table; only counter bump needed.
  messageService.onAliasMessageReceived = () {
    Log.d('[IndexerProvider] New alias message received, refreshing UI...');
    bumpRefresh();
  };

  // Silent push wake → chain scan, then refresh.
  indexerService.onPushWakeup = () async {
    await messageService.onPushWakeup();
    bumpRefresh();
  };
}

// ============================================================================
// STATUS
// ============================================================================

enum IndexerStatus { disconnected, connecting, connected, error }

final indexerStatusProvider = StateProvider<IndexerStatus>(
  (ref) => IndexerStatus.disconnected,
);
