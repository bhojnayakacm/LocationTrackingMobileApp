import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/location_record.dart';

/// Database Helper - Singleton for SQLite operations
///
/// Handles all local persistence for location records.
/// This is the core of the "Offline-First" architecture.
class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  // Database configuration
  static const String _databaseName = 'exec_tracker.db';
  static const int _databaseVersion = 1;

  // Table names
  static const String tableLocations = 'location_records';

  /// Get database instance (lazy initialization)
  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB();
    return _database!;
  }

  /// Initialize the database
  Future<Database> _initDB() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, _databaseName);

    return await openDatabase(
      path,
      version: _databaseVersion,
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
    );
  }

  /// Create database tables
  Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $tableLocations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        executive_id TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        timestamp TEXT NOT NULL,
        is_synced INTEGER DEFAULT 0,
        retry_count INTEGER DEFAULT 0,
        error_message TEXT,
        created_at TEXT DEFAULT CURRENT_TIMESTAMP
      )
    ''');

    // Index for faster querying of unsynced records
    await db.execute('''
      CREATE INDEX idx_is_synced ON $tableLocations (is_synced)
    ''');

    // Index for timestamp-based queries
    await db.execute('''
      CREATE INDEX idx_timestamp ON $tableLocations (timestamp)
    ''');
  }

  /// Handle database upgrades
  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    // Future migrations go here
    if (oldVersion < 2) {
      // Example: await db.execute('ALTER TABLE ...');
    }
  }

  // ============================================
  // CRUD Operations for Location Records
  // ============================================

  /// Insert a new location record
  Future<int> insertLocation(LocationRecord record) async {
    final db = await database;
    return await db.insert(
      tableLocations,
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Insert multiple location records in a batch
  Future<void> insertLocations(List<LocationRecord> records) async {
    final db = await database;
    final batch = db.batch();

    for (final record in records) {
      batch.insert(
        tableLocations,
        record.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
  }

  /// Get all unsynced location records
  Future<List<LocationRecord>> getUnsyncedLocations({int limit = 50}) async {
    final db = await database;
    final maps = await db.query(
      tableLocations,
      where: 'is_synced = ?',
      whereArgs: [0],
      orderBy: 'timestamp ASC',
      limit: limit,
    );

    return maps.map((map) => LocationRecord.fromMap(map)).toList();
  }

  /// Get count of unsynced records
  Future<int> getUnsyncedCount() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM $tableLocations WHERE is_synced = 0',
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// Get total record count
  Future<int> getTotalCount() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM $tableLocations',
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// Mark records as synced (after successful API call)
  Future<void> markAsSynced(List<int> ids) async {
    if (ids.isEmpty) return;

    final db = await database;
    final placeholders = ids.map((_) => '?').join(',');

    await db.update(
      tableLocations,
      {'is_synced': 1},
      where: 'id IN ($placeholders)',
      whereArgs: ids,
    );
  }

  /// Delete synced records older than specified days
  Future<int> deleteOldSyncedRecords({int olderThanDays = 7}) async {
    final db = await database;
    final cutoffDate = DateTime.now().subtract(Duration(days: olderThanDays));

    return await db.delete(
      tableLocations,
      where: 'is_synced = 1 AND timestamp < ?',
      whereArgs: [cutoffDate.toIso8601String()],
    );
  }

  /// Update retry count for failed records
  Future<void> incrementRetryCount(List<int> ids, String? errorMessage) async {
    if (ids.isEmpty) return;

    final db = await database;
    final placeholders = ids.map((_) => '?').join(',');

    await db.rawUpdate(
      '''
      UPDATE $tableLocations
      SET retry_count = retry_count + 1, error_message = ?
      WHERE id IN ($placeholders)
      ''',
      [errorMessage, ...ids],
    );
  }

  /// Get records that have failed too many times
  Future<List<LocationRecord>> getFailedRecords({int maxRetries = 5}) async {
    final db = await database;
    final maps = await db.query(
      tableLocations,
      where: 'is_synced = 0 AND retry_count >= ?',
      whereArgs: [maxRetries],
    );

    return maps.map((map) => LocationRecord.fromMap(map)).toList();
  }

  /// Get location statistics
  Future<Map<String, dynamic>> getStats() async {
    final db = await database;

    final total = await getTotalCount();
    final unsynced = await getUnsyncedCount();
    final synced = total - unsynced;

    final oldestUnsynced = await db.query(
      tableLocations,
      columns: ['timestamp'],
      where: 'is_synced = 0',
      orderBy: 'timestamp ASC',
      limit: 1,
    );

    final latestRecord = await db.query(
      tableLocations,
      columns: ['timestamp', 'latitude', 'longitude'],
      orderBy: 'timestamp DESC',
      limit: 1,
    );

    return {
      'total': total,
      'synced': synced,
      'unsynced': unsynced,
      'oldestUnsynced': oldestUnsynced.isNotEmpty
          ? DateTime.parse(oldestUnsynced.first['timestamp'] as String)
          : null,
      'latestRecord': latestRecord.isNotEmpty ? latestRecord.first : null,
    };
  }

  /// Close the database
  Future<void> close() async {
    final db = await database;
    await db.close();
    _database = null;
  }

  /// Clear all data (for testing or logout)
  Future<void> clearAll() async {
    final db = await database;
    await db.delete(tableLocations);
  }
}
