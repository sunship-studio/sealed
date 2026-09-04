// Response models for the indexer MiMC leaf API (GET /mimc/leaves, /mimc/state).
// The leaf cache is a trustless accelerator: the client rebuilds the path from
// these leaves and verifies the root on-chain (see mimc_path.dart) before
// proving. Hex fields are parsed to BigInt for the tree builder.

/// One ingested deposit leaf (authoritative on-chain index/leaf/root).
class MimcLeafEntry {
  const MimcLeafEntry({
    required this.index,
    required this.leafHex,
    required this.rootHex,
    required this.round,
  });

  final int index;
  final String leafHex; // 64-char lowercase hex
  final String rootHex; // post-insert root
  final int round;

  BigInt get leaf => BigInt.parse(leafHex, radix: 16);
  BigInt get root => BigInt.parse(rootHex, radix: 16);

  factory MimcLeafEntry.fromJson(Map<String, dynamic> j) => MimcLeafEntry(
        index: (j['index'] as num).toInt(),
        leafHex: j['leaf'] as String,
        rootHex: j['root'] as String,
        round: (j['round'] as num).toInt(),
      );
}

/// GET /mimc/leaves response.
class MimcLeavesResponse {
  const MimcLeavesResponse({
    required this.leafCount,
    required this.latestIndex,
    required this.latestRootHex,
    required this.leaves,
  });

  final int leafCount;
  final int latestIndex;
  final String? latestRootHex;
  final List<MimcLeafEntry> leaves;

  /// Ordered BigInt leaf list for the path builder.
  List<BigInt> get leafBigInts =>
      leaves.map((e) => e.leaf).toList(growable: false);

  factory MimcLeavesResponse.fromJson(Map<String, dynamic> j) =>
      MimcLeavesResponse(
        leafCount: (j['leafCount'] as num).toInt(),
        latestIndex: (j['latestIndex'] as num).toInt(),
        latestRootHex: j['latestRoot'] as String?,
        leaves: (j['leaves'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .map(MimcLeafEntry.fromJson)
            .toList(growable: false),
      );
}

/// GET /mimc/state response.
class MimcState {
  const MimcState({
    required this.leafCount,
    required this.latestIndex,
    required this.latestRootHex,
  });

  final int leafCount;
  final int latestIndex;
  final String? latestRootHex;

  factory MimcState.fromJson(Map<String, dynamic> j) => MimcState(
        leafCount: (j['leafCount'] as num).toInt(),
        latestIndex: (j['latestIndex'] as num).toInt(),
        latestRootHex: j['latestRoot'] as String?,
      );
}
