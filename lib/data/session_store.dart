import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/session_models.dart';

/// Persistência local (SQLite) das sessões de luta.
class SessionStore {
  Database? _db;
  Future<Database>? _opening;

  Future<Database> get _database {
    final db = _db;
    if (db != null) return Future.value(db);
    return _opening ??= _open().then((d) => _db = d);
  }

  Future<Database> _open() async {
    final dir = await getDatabasesPath();
    return openDatabase(
      p.join(dir, 'controle_sumo.db'),
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE sessions(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            started_at TEXT NOT NULL,
            ended_at TEXT,
            device TEXT,
            origin TEXT NOT NULL,
            end_reason TEXT,
            config_json TEXT
          )''');
        await db.execute('''
          CREATE TABLE samples(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            session_id INTEGER NOT NULL,
            received_at TEXT NOT NULL,
            source TEXT NOT NULL,
            state TEXT,
            mode TEXT,
            strategy TEXT,
            d_left INTEGER,
            d_center INTEGER,
            d_right INTEGER,
            edges TEXT,
            rssi INTEGER
          )''');
        await db.execute('''
          CREATE TABLE events(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            session_id INTEGER NOT NULL,
            received_at TEXT NOT NULL,
            kind TEXT NOT NULL,
            detail TEXT
          )''');
        await db.execute(
            'CREATE INDEX idx_samples_session ON samples(session_id)');
        await db
            .execute('CREATE INDEX idx_events_session ON events(session_id)');
      },
    );
  }

  Future<int> createSession({
    required DateTime startedAt,
    required String origin,
    String? device,
    String? configJson,
  }) async {
    final db = await _database;
    return db.insert('sessions', {
      'started_at': startedAt.toUtc().toIso8601String(),
      'origin': origin,
      'device': device,
      'config_json': configJson,
    });
  }

  Future<void> finishSession(int id,
      {required DateTime endedAt, required String reason}) async {
    final db = await _database;
    await db.update(
      'sessions',
      {'ended_at': endedAt.toUtc().toIso8601String(), 'end_reason': reason},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> insertSamples(int sessionId, List<SampleRow> rows) async {
    if (rows.isEmpty) return;
    final db = await _database;
    final batch = db.batch();
    for (final r in rows) {
      batch.insert('samples', {...r.toMap(), 'session_id': sessionId});
    }
    await batch.commit(noResult: true);
  }

  Future<void> insertEvents(int sessionId, List<EventRow> rows) async {
    if (rows.isEmpty) return;
    final db = await _database;
    final batch = db.batch();
    for (final r in rows) {
      batch.insert('events', {...r.toMap(), 'session_id': sessionId});
    }
    await batch.commit(noResult: true);
  }

  Future<List<SessionInfo>> listSessions() async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT s.*, (SELECT COUNT(*) FROM samples WHERE session_id = s.id) AS sample_count
      FROM sessions s ORDER BY s.id DESC''');
    return rows.map(SessionInfo.fromMap).toList();
  }

  Future<List<SampleRow>> samples(int sessionId) async {
    final db = await _database;
    final rows = await db.query('samples',
        where: 'session_id = ?', whereArgs: [sessionId], orderBy: 'id');
    return rows.map(SampleRow.fromMap).toList();
  }

  Future<List<EventRow>> events(int sessionId) async {
    final db = await _database;
    final rows = await db.query('events',
        where: 'session_id = ?', whereArgs: [sessionId], orderBy: 'id');
    return rows.map(EventRow.fromMap).toList();
  }

  Future<void> deleteSession(int id) async {
    final db = await _database;
    await db.transaction((txn) async {
      await txn.delete('samples', where: 'session_id = ?', whereArgs: [id]);
      await txn.delete('events', where: 'session_id = ?', whereArgs: [id]);
      await txn.delete('sessions', where: 'id = ?', whereArgs: [id]);
    });
  }
}
