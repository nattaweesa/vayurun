import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class RunDb {
  static Database? _db;

  static Future<Database> instance() async {
    if (_db != null) return _db!;
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, 'vayu_run.db');

    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE runs(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            start_at INTEGER NOT NULL,
            end_at INTEGER NOT NULL,
            duration_sec INTEGER NOT NULL,
            distance_m REAL NOT NULL,
            avg_pace_sec_per_km INTEGER NOT NULL
          );
        ''');

        await db.execute('''
          CREATE TABLE points(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            run_id INTEGER NOT NULL,
            lat REAL NOT NULL,
            lon REAL NOT NULL,
            ts INTEGER NOT NULL,
            FOREIGN KEY(run_id) REFERENCES runs(id) ON DELETE CASCADE
          );
        ''');

        await db.execute('CREATE INDEX idx_points_run_id ON points(run_id);');
      },
    );

    // Ensure FK constraints enabled
    await _db!.execute('PRAGMA foreign_keys = ON;');
    return _db!;
  }
}
