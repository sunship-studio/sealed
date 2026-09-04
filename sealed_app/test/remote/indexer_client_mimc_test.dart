// MiMC leaf API surface on IndexerClient (F2.1): getMimcLeaves / getMimcState
// parse the indexer response, and the returned leaves drive the path builder.
// Strategy mirrors indexer_client_roots_test.dart — inject a Dio with a scripted
// HttpClientAdapter serving canned JSON.

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sealed_app/infra/network/indexer_client.dart';
import 'package:sealed_app/infra/zk/mimc_bn254.dart';
import 'package:sealed_app/infra/zk/mimc_path.dart';

class _ScriptedAdapter implements HttpClientAdapter {
  final Map<String, Map<String, dynamic>> byPath;
  int statusCode;
  final List<RequestOptions> seen = [];
  _ScriptedAdapter(this.byPath, {this.statusCode = 200});

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    seen.add(options);
    final body = byPath[options.path] ?? <String, dynamic>{};
    return ResponseBody.fromBytes(
      Uint8List.fromList(utf8.encode(jsonEncode(body))),
      statusCode,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

String _hex64(BigInt x) => x.toRadixString(16).padLeft(64, '0');

void main() {
  // Two real leaves + the tree root the builder produces for them.
  final BigInt leaf0 = mimc1(BigInt.from(11));
  final BigInt leaf1 = mimc1(BigInt.from(22));
  final BigInt root = mimcPathFromLeaves(<BigInt>[leaf0, leaf1], 1).root;

  IndexerClient clientWith(Map<String, Map<String, dynamic>> routes) {
    final dio = Dio(BaseOptions(baseUrl: 'https://indexer.test'));
    dio.httpClientAdapter = _ScriptedAdapter(routes);
    return IndexerClient(baseUrl: 'https://indexer.test', dioClient: dio);
  }

  test('getMimcLeaves parses the ordered set + feeds the path builder', () async {
    final client = clientWith({
      '/mimc/leaves': {
        'leafCount': 2,
        'latestIndex': 1,
        'latestRoot': _hex64(root),
        'sinceIndex': 0,
        'leaves': [
          {'index': 0, 'leaf': _hex64(leaf0), 'root': _hex64(root), 'round': 100},
          {'index': 1, 'leaf': _hex64(leaf1), 'root': _hex64(root), 'round': 101},
        ],
      },
    });

    final res = await client.getMimcLeaves();
    expect(res, isNotNull);
    expect(res!.leafCount, 2);
    expect(res.leaves.length, 2);
    expect(res.leaves[1].leaf, leaf1);

    // Path built from the fetched leaves rebuilds to the reported root.
    final leaves = res.leafBigInts;
    final myIndex = mimcFindLeafIndex(leaves, leaf1);
    expect(myIndex, 1);
    final path = mimcPathFromLeaves(leaves, myIndex);
    expect(path.root, BigInt.parse(res.latestRootHex!, radix: 16));
  });

  test('getMimcState parses state', () async {
    final client = clientWith({
      '/mimc/state': {'leafCount': 2, 'latestIndex': 1, 'latestRoot': _hex64(root)},
    });
    final st = await client.getMimcState();
    expect(st, isNotNull);
    expect(st!.leafCount, 2);
    expect(st.latestIndex, 1);
    expect(st.latestRootHex, _hex64(root));
  });

  test('non-200 returns null (caller falls back to on-chain rebuild)', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://indexer.test'));
    dio.httpClientAdapter = _ScriptedAdapter({}, statusCode: 503);
    final client = IndexerClient(baseUrl: 'https://indexer.test', dioClient: dio);
    expect(await client.getMimcLeaves(), isNull);
  });
}
