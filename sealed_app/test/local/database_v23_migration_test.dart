/// Alias-invite "one pending per peer" — DB v22 → v23 migration test
/// (`peer_wallet` on `pending_invites`).
///
/// Verifies:
///  - Upgrade from a v22-shaped table (no `peer_wallet` column): the guarded
///    ALTER adds the nullable column, existing rows backfill to NULL, existing
///    data survives.
///  - Re-running the guarded block (e.g. fresh-create-from-onCreate path where
///    the table already carries the column) does NOT throw "duplicate column
///    name".
///  - Fresh create has the column (nullable).
///
/// SQL strings are inlined (mirror database.dart §_onCreate pending_invites /
/// §_onUpgrade v23 block). Tests run on sqflite_ffi against in-memory DBs and
/// bypass SQLCipher/dekResolver.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// ─── V22 pending_invites shape WITHOUT peer_wallet (what real v22 DBs have) ──

const _v22PendingInvites = '''
  CREATE TABLE pending_invites (
    invite_ref       TEXT PRIMARY KEY,
    alias_display    TEXT NOT NULL,
    is_creator       INTEGER NOT NULL,
    status           TEXT NOT NULL,
    created_at       INTEGER NOT NULL,
    invite_dismissed INTEGER NOT NULL DEFAULT 0
  )
''';

// ─── V23 pending_invites shape (mirror database.dart §_onCreate) ─────────────

const _v23PendingInvites = '''
  CREATE TABLE pending_invites (
    invite_ref       TEXT PRIMARY KEY,
    alias_display    TEXT NOT NULL,
    is_creator       INTEGER NOT NULL,
    status           TEXT NOT NULL,
    created_at       INTEGER NOT NULL,
    invite_dismissed INTEGER NOT NULL DEFAULT 0,
    peer_wallet      TEXT
  )
''';

// ─── V23 upgrade logic (mirror database.dart §_onUpgrade v23 block) ──────────

Future<void> _applyV23Upgrade(Database db) async {
  final cols = await db.rawQuery('PRAGMA table_info(pending_invites)');
  final hasColumn = cols.any((c) => c['name'] == 'peer_wallet');
  if (!hasColumn) {
    await db.execute('ALTER TABLE pending_invites ADD COLUMN peer_wallet TEXT');
  }
}

Future<void> _insertInvite(Database db, String ref) async {
  await db.insert('pending_invites', {
    'invite_ref': ref,
    'alias_display': 'Alias Chat',
    'is_creator': 1,
    'status': 'pending',
    'created_at': 1000,
  });
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('DB v23 — upgrade from v22 (column added + backfill NULL)', () {
    late Database db;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await db.execute(_v22PendingInvites);
      await _insertInvite(db, 'deadbeef');
      await _applyV23Upgrade(db);
    });

    tearDown(() async => db.close());

    test('peer_wallet column exists and is nullable', () async {
      final info = await db.rawQuery('PRAGMA table_info(pending_invites)');
      final col = info.singleWhere((c) => c['name'] == 'peer_wallet');
      expect(col['notnull'], 0);
    });

    test('existing row survives and backfills peer_wallet = NULL', () async {
      final r = (await db.query('pending_invites')).single;
      expect(r['invite_ref'], 'deadbeef');
      expect(r['peer_wallet'], isNull);
    });

    test('new row can store a peer_wallet', () async {
      await db.insert('pending_invites', {
        'invite_ref': 'cafe',
        'alias_display': 'Alias Chat',
        'is_creator': 1,
        'status': 'pending',
        'created_at': 2000,
        'peer_wallet': 'WALLETAAAA',
      });
      final r = (await db.query(
        'pending_invites',
        where: 'invite_ref = ?',
        whereArgs: ['cafe'],
      )).single;
      expect(r['peer_wallet'], 'WALLETAAAA');
    });
  });

  group('DB v23 — guarded re-run (table already has column)', () {
    late Database db;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await db.execute(_v23PendingInvites);
    });

    tearDown(() async => db.close());

    test('pragma-guarded v23 block does not throw duplicate-column', () async {
      await _insertInvite(db, 'deadbeef');
      await _applyV23Upgrade(db); // must not throw
      expect(await db.query('pending_invites'), hasLength(1));
    });
  });

  group('DB v23 — fresh create', () {
    late Database db;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await db.execute(_v23PendingInvites);
    });

    tearDown(() async => db.close());

    test('fresh table carries nullable peer_wallet', () async {
      final info = await db.rawQuery('PRAGMA table_info(pending_invites)');
      final col = info.singleWhere((c) => c['name'] == 'peer_wallet');
      expect(col['notnull'], 0);
    });
  });
}
