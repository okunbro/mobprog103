import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class DatabaseMigrationHelper {
  DatabaseMigrationHelper._init();

  static final DatabaseMigrationHelper instance =
      DatabaseMigrationHelper._init();

  static const int currentVersion = 4;
  static const String _dbName = 'migration_demo.db';

  final List<String> _logs = [];

  List<String> get logs => List.unmodifiable(_logs);

  void _clearLogs() {
    _logs.clear();
  }

  void _addLog(String message) {
    _logs.add(message);
  }

  Future<String> _getDbPath() async {
    final dbPath = await getDatabasesPath();
    return join(dbPath, _dbName);
  }

  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future<void> prepareDemoDatabaseV1() async {
    _clearLogs();
    _addLog('=== Підготовка демонстраційної бази даних ===');

    final path = await _getDbPath();

    await deleteDatabase(path);
    _addLog('Попередню базу даних видалено');

    final db = await openDatabase(
      path,
      version: 1,
      onConfigure: _onConfigure,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE users (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            email TEXT NOT NULL
          )
        ''');

        await db.insert('users', {
          'name': 'Тестовий користувач',
          'email': 'test@example.com',
        });
      },
    );

    final version = await db.getVersion();
    await db.close();

    _addLog('Створено базу даних версії $version');
    _addLog('Додано 1 демонстраційний запис у таблицю users');
    _addLog('У версії 1 поле phone і таблиця preferences відсутні');
  }

  Future<void> migrateDemoDatabaseToV4() async {
    _clearLogs();
    _addLog('=== Запуск міграції 1 -> 4 ===');

    final path = await _getDbPath();

    final db = await openDatabase(
      path,
      version: currentVersion,
      onConfigure: _onConfigure,
      onCreate: (db, version) async {
        await _createDatabaseToVersion(db, version);
      },
      onUpgrade: _upgradeDB,
      onDowngrade: onDatabaseDowngradeDelete,
    );

    final version = await db.getVersion();
    await db.close();

    _addLog('Поточна версія бази даних після міграції: $version');
    _addLog('=== Міграцію завершено успішно ===');
  }

  Future<void> _createDatabaseToVersion(Database db, int version) async {
    await db.execute('''
      CREATE TABLE users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        email TEXT NOT NULL
      )
    ''');

    if (version >= 2) {
      await db.execute('ALTER TABLE users ADD COLUMN phone TEXT');
    }

    if (version >= 3) {
      await db.execute('''
        CREATE TABLE preferences (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          userId INTEGER NOT NULL,
          theme TEXT NOT NULL DEFAULT 'light',
          language TEXT NOT NULL DEFAULT 'uk',
          FOREIGN KEY (userId) REFERENCES users(id) ON DELETE CASCADE
        )
      ''');

      await db.execute('''
        INSERT INTO preferences (userId, theme, language)
        SELECT id, 'light', 'uk' FROM users
      ''');
    }

    if (version >= 4) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_users_email ON users(email)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_pref_user ON preferences(userId)',
      );
    }
  }

  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    _addLog('Початок міграції: $oldVersion -> $newVersion');

    await db.transaction((txn) async {
      final batch = txn.batch();

      if (oldVersion < 2) {
        _addLog('Міграція 1 -> 2: додаємо поле phone');
        batch.execute('ALTER TABLE users ADD COLUMN phone TEXT');
      }

      if (oldVersion < 3) {
        _addLog('Міграція 2 -> 3: створюємо таблицю preferences');

        batch.execute('''
          CREATE TABLE preferences (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            userId INTEGER NOT NULL,
            theme TEXT NOT NULL DEFAULT 'light',
            language TEXT NOT NULL DEFAULT 'uk',
            FOREIGN KEY (userId) REFERENCES users(id) ON DELETE CASCADE
          )
        ''');

        batch.execute('''
          INSERT INTO preferences (userId, theme, language)
          SELECT id, 'light', 'uk' FROM users
        ''');
      }

      if (oldVersion < 4) {
        _addLog('Міграція 3 -> 4: створюємо індекси');

        batch.execute(
          'CREATE INDEX IF NOT EXISTS idx_users_email ON users(email)',
        );
        batch.execute(
          'CREATE INDEX IF NOT EXISTS idx_pref_user ON preferences(userId)',
        );
      }

      await batch.commit(noResult: true);
    });

    await _verifyIntegrity(db);
    _addLog('Перевірка цілісності БД: OK');
  }

  Future<void> _verifyIntegrity(Database db) async {
    final result = await db.rawQuery('PRAGMA integrity_check');

    if (result.isEmpty || result.first.values.first != 'ok') {
      throw Exception('Перевірка цілісності БД не пройдена');
    }
  }

  Future<Database> _openExistingDatabase() async {
    final path = await _getDbPath();
    return openDatabase(
      path,
      onConfigure: _onConfigure,
    );
  }

  Future<int> getDatabaseVersion() async {
    final db = await _openExistingDatabase();
    final version = await db.getVersion();
    await db.close();
    return version;
  }

  Future<List<Map<String, Object?>>> getTableInfo(String tableName) async {
    final db = await _openExistingDatabase();
    final result = await db.rawQuery('PRAGMA table_info($tableName)');
    await db.close();
    return result;
  }

  Future<List<Map<String, Object?>>> getIndexList(String tableName) async {
    final db = await _openExistingDatabase();
    final result = await db.rawQuery('PRAGMA index_list($tableName)');
    await db.close();
    return result;
  }

  Future<bool> tableExists(String tableName) async {
    final db = await _openExistingDatabase();

    final result = await db.rawQuery('''
      SELECT name
      FROM sqlite_master
      WHERE type = 'table' AND name = ?
    ''', [tableName]);

    await db.close();
    return result.isNotEmpty;
  }

  Future<String> exportSchema() async {
    final db = await _openExistingDatabase();

    final tables = await db.rawQuery('''
      SELECT sql
      FROM sqlite_master
      WHERE type = 'table'
        AND name NOT LIKE 'sqlite_%'
      ORDER BY name
    ''');

    final indexes = await db.rawQuery('''
      SELECT sql
      FROM sqlite_master
      WHERE type = 'index'
        AND name NOT LIKE 'sqlite_%'
      ORDER BY name
    ''');

    final buffer = StringBuffer();

    final version = await db.getVersion();
    buffer.writeln('-- Поточна версія бази даних: $version');
    buffer.writeln('-- Схема бази даних');
    buffer.writeln();

    buffer.writeln('-- Таблиці');
    for (final table in tables) {
      final sql = table['sql'];
      if (sql != null) {
        buffer.writeln('$sql;');
        buffer.writeln();
      }
    }

    buffer.writeln('-- Індекси');
    for (final index in indexes) {
      final sql = index['sql'];
      if (sql != null) {
        buffer.writeln('$sql;');
        buffer.writeln();
      }
    }

    await db.close();
    return buffer.toString();
  }
}