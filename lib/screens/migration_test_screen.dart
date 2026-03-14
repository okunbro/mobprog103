import 'package:flutter/material.dart';
import '../data/database_migration_helper.dart';

class MigrationTestScreen extends StatefulWidget {
  const MigrationTestScreen({super.key});

  @override
  State<MigrationTestScreen> createState() => _MigrationTestScreenState();
}

class _MigrationTestScreenState extends State<MigrationTestScreen> {
  final _dbHelper = DatabaseMigrationHelper.instance;

  int? _currentVersion;
  bool _preferencesExists = false;
  String _schema = '';
  List<Map<String, Object?>> _usersTableInfo = [];
  List<Map<String, Object?>> _indexes = [];
  List<String> _logs = [];

  bool _isLoading = true;
  bool _isMigrating = false;

  @override
  void initState() {
    super.initState();
    _prepareDemoDatabase();
  }

  Future<void> _prepareDemoDatabase() async {
    setState(() {
      _isLoading = true;
    });

    try {
      await _dbHelper.prepareDemoDatabaseV1();
      await _loadDatabaseInfo();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _logs = _dbHelper.logs;
        _isLoading = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Помилка підготовки бази даних: $e')),
      );
    }
  }

  Future<void> _loadDatabaseInfo() async {
    try {
      final version = await _dbHelper.getDatabaseVersion();
      final schema = await _dbHelper.exportSchema();
      final tableInfo = await _dbHelper.getTableInfo('users');
      final indexes = await _dbHelper.getIndexList('users');
      final preferencesExists = await _dbHelper.tableExists('preferences');

      if (!mounted) return;

      setState(() {
        _currentVersion = version;
        _schema = schema;
        _usersTableInfo = tableInfo;
        _indexes = indexes;
        _preferencesExists = preferencesExists;
        _logs = _dbHelper.logs;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _logs = _dbHelper.logs;
        _isLoading = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Помилка завантаження даних: $e')),
      );
    }
  }

  Future<void> _runMigration() async {
    setState(() {
      _isMigrating = true;
    });

    try {
      await _dbHelper.migrateDemoDatabaseToV4();
      await _loadDatabaseInfo();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Міграцію до версії 4 виконано успішно')),
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _logs = _dbHelper.logs;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Помилка міграції: $e')),
      );
    } finally {
      if (!mounted) return;

      setState(() {
        _isMigrating = false;
      });
    }
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildVersionCard() {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.storage, color: Colors.blue),
        title: const Text('Поточна версія бази даних'),
        subtitle: Text('${_currentVersion ?? '-'}'),
      ),
    );
  }

  Widget _buildPreferencesCard() {
    return Card(
      child: ListTile(
        leading: Icon(
          _preferencesExists ? Icons.check_circle : Icons.cancel,
          color: _preferencesExists ? Colors.green : Colors.red,
        ),
        title: const Text('Таблиця preferences'),
        subtitle: Text(_preferencesExists ? 'Існує' : 'Відсутня'),
      ),
    );
  }

  Widget _buildColumnsList() {
    if (_usersTableInfo.isEmpty) {
      return const Text('Немає даних про таблицю users');
    }

    return Column(
      children: _usersTableInfo.map((col) {
        final name = '${col['name'] ?? ''}';
        final type = '${col['type'] ?? ''}';
        final notNull = col['notnull'] == 1 ? 'NOT NULL' : 'NULL';

        return Card(
          child: ListTile(
            leading: const Icon(Icons.view_column),
            title: Text(name),
            subtitle: Text('$type, $notNull'),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildIndexesList() {
    if (_indexes.isEmpty) {
      return const Text('Індекси відсутні');
    }

    return Column(
      children: _indexes.map((idx) {
        final name = '${idx['name'] ?? ''}';
        final unique = idx['unique'] == 1 ? 'Так' : 'Ні';

        return Card(
          child: ListTile(
            leading: const Icon(Icons.speed),
            title: Text(name),
            subtitle: Text('Унікальний: $unique'),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildLogs() {
    final text = _logs.isEmpty ? 'Логи ще відсутні' : _logs.join('\n');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade200,
        borderRadius: BorderRadius.circular(12),
      ),
      child: SelectableText(
        text,
        style: const TextStyle(
          fontFamily: 'monospace',
          fontSize: 13,
        ),
      ),
    );
  }

  Widget _buildSchema() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade200,
        borderRadius: BorderRadius.circular(12),
      ),
      child: SelectableText(
        _schema.isEmpty ? 'Схема ще не завантажена' : _schema,
        style: const TextStyle(
          fontFamily: 'monospace',
          fontSize: 13,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Тест міграції SQLite'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildVersionCard(),
                const SizedBox(height: 12),
                _buildPreferencesCard(),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: _isMigrating ? null : _runMigration,
                  icon: _isMigrating
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upgrade),
                  label: Text(
                    _isMigrating
                        ? 'Виконується міграція...'
                        : 'Оновити базу даних до версії 4',
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _prepareDemoDatabase,
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Скинути демонстрацію до версії 1'),
                ),
                const SizedBox(height: 24),
                _buildSectionTitle('Структура таблиці users'),
                _buildColumnsList(),
                const SizedBox(height: 24),
                _buildSectionTitle('Індекси таблиці users'),
                _buildIndexesList(),
                const SizedBox(height: 24),
                _buildSectionTitle('Логи процесу'),
                _buildLogs(),
                const SizedBox(height: 24),
                _buildSectionTitle('Схема бази даних'),
                _buildSchema(),
                const SizedBox(height: 24),
              ],
            ),
    );
  }
}