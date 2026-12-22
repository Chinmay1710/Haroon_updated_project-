import 'dart:convert';
import '../utils/io_helper_stub.dart'
    if (dart.library.html) '../utils/io_helper_web.dart'
    if (dart.library.io) '../utils/io_helper_io.dart';
import 'local_storage_service.dart';

class KarigarMonthlyStatement {
  final int workerId;
  final int year;
  final int month;
  final double openingNet;
  final List<Map<String, dynamic>> entries;
  final int monthPieces;
  final double monthEarned;
  final double monthAdvance;
  final double closingNet;

  KarigarMonthlyStatement({
    required this.workerId,
    required this.year,
    required this.month,
    required this.openingNet,
    required this.entries,
    required this.monthPieces,
    required this.monthEarned,
    required this.monthAdvance,
    required this.closingNet,
  });
}

class KarigarService {
  static const String _workersFile = 'haroon_karigar_workers.json';
  static const String _ratesFile = 'haroon_karigar_rates.json';
  static const String _entriesFile = 'haroon_karigar_entries.json';

  static List<Map<String, dynamic>>? _memoryWorkers;
  static Map<String, Map<String, double>>? _memoryRates;
  static List<Map<String, dynamic>>? _memoryEntries;

  static void resetMemoryCache() {
    _memoryWorkers = null;
    _memoryRates = null;
    _memoryEntries = null;
  }

  static Map<String, Map<String, double>> defaultCommonRates() {
    return {
      'Cutting': {
        'Shirt': 40.0,
        'Pant': 50.0,
        'Kurta': 45.0,
        'Pajama': 30.0,
        'Safari Suit': 120.0,
        'Blazer / Coat': 250.0,
        'Sherwani': 300.0,
        'Sadri / Waistcoat': 80.0,
      },
      'Stitching': {
        'Shirt': 150.0,
        'Pant': 200.0,
        'Kurta': 180.0,
        'Pajama': 100.0,
        'Safari Suit': 500.0,
        'Blazer / Coat': 1000.0,
        'Sherwani': 1200.0,
        'Sadri / Waistcoat': 350.0,
      },
    };
  }

  // -------------------------------------------------------------
  // WORKERS CRUD
  // -------------------------------------------------------------
  static Future<List<Map<String, dynamic>>> getWorkers() async {
    if (_memoryWorkers != null) {
      return _memoryWorkers!.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    try {
      final raw = await readJsonFromFile(_workersFile);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _memoryWorkers = decoded
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          return _memoryWorkers!.map((e) => Map<String, dynamic>.from(e)).toList();
        }
      }
    } catch (_) {}
    _memoryWorkers = [];
    return [];
  }

  static Future<void> saveWorkers(List<Map<String, dynamic>> workers) async {
    _memoryWorkers = workers.map((e) => Map<String, dynamic>.from(e)).toList();
    try {
      await saveJsonToFile(_workersFile, jsonEncode(_memoryWorkers));
      LocalStorageService.notifyDataChanged();
    } catch (_) {}
  }

  static Future<Map<String, dynamic>> saveWorker({
    int? id,
    required String name,
    String mobile = '',
    required String role, // 'Cutting' | 'Stitching' | 'Daily'
    String defaultGarment = '',
    double dailyRate = 0.0,
  }) async {
    final workers = await getWorkers();
    int finalId = id ?? 0;
    if (finalId <= 0) {
      int maxId = 0;
      for (final w in workers) {
        final wid = (w['id'] as num?)?.toInt() ?? 0;
        if (wid > maxId) maxId = wid;
      }
      finalId = maxId + 1;
    }

    final record = <String, dynamic>{
      'id': finalId,
      'name': name.trim(),
      'mobile': mobile.trim(),
      'role': role.trim(),
      'default_garment': defaultGarment.trim(),
      'daily_rate': dailyRate,
      'updated_at': DateTime.now().toIso8601String(),
    };

    final idx = workers.indexWhere((w) => (w['id'] as num?)?.toInt() == finalId);
    if (idx >= 0) {
      record['created_at'] = workers[idx]['created_at'] ?? DateTime.now().toIso8601String();
      workers[idx] = record;
    } else {
      record['created_at'] = DateTime.now().toIso8601String();
      workers.add(record);
    }

    await saveWorkers(workers);
    return record;
  }

  static Future<void> deleteWorker(int workerId) async {
    final workers = await getWorkers();
    workers.removeWhere((w) => (w['id'] as num?)?.toInt() == workerId);
    await saveWorkers(workers);

    final entries = await getEntries();
    entries.removeWhere((e) => (e['worker_id'] as num?)?.toInt() == workerId);
    await saveEntries(entries);
  }

  /// Returns Cutting worker names from the unified Workers module.
  /// Automatically migrates any legacy names saved in old Settings list once.
  static Future<List<String>> getCuttingWorkerNames() async {
    try {
      final legacyNames = await LocalStorageService.getCuttingWorkers();
      if (legacyNames.isNotEmpty) {
        final existing = await getWorkers();
        bool changed = false;
        for (final rawName in legacyNames) {
          final clean = rawName.trim();
          if (clean.isEmpty) continue;
          final alreadyPresent = existing.any(
            (w) => (w['name'] ?? '').toString().trim().toLowerCase() == clean.toLowerCase(),
          );
          if (!alreadyPresent) {
            await saveWorker(
              name: clean,
              role: 'Cutting',
              defaultGarment: 'Shirt',
            );
            changed = true;
          }
        }
        if (changed) {
          await LocalStorageService.saveCuttingWorkers([]);
        } else {
          await LocalStorageService.saveCuttingWorkers([]);
        }
      }
    } catch (_) {}

    final workers = await getWorkers();
    return workers
        .where((w) => (w['role'] ?? '').toString().trim().toLowerCase() == 'cutting')
        .map((w) => (w['name'] ?? '').toString().trim())
        .where((name) => name.isNotEmpty)
        .toList();
  }

  // -------------------------------------------------------------
  // COMMON ROLE RATES (Cutting / Stitching)
  // -------------------------------------------------------------
  static Future<Map<String, Map<String, double>>> getCommonRates() async {
    if (_memoryRates != null) {
      return _cloneRates(_memoryRates!);
    }
    try {
      final raw = await readJsonFromFile(_ratesFile);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final parsed = <String, Map<String, double>>{};
          for (final role in ['Cutting', 'Stitching']) {
            final roleMap = <String, double>{};
            final source = decoded[role];
            if (source is Map) {
              source.forEach((k, v) {
                if (v is num) {
                  roleMap[k.toString()] = v.toDouble();
                }
              });
            }
            parsed[role] = roleMap;
          }
          _memoryRates = parsed;
          return _cloneRates(parsed);
        }
      }
    } catch (_) {}

    final defs = defaultCommonRates();
    _memoryRates = _cloneRates(defs);
    return defs;
  }

  static Map<String, Map<String, double>> _cloneRates(Map<String, Map<String, double>> src) {
    final copy = <String, Map<String, double>>{};
    src.forEach((role, map) {
      copy[role] = Map<String, double>.from(map);
    });
    return copy;
  }

  static Future<void> saveCommonRates(Map<String, Map<String, double>> rates) async {
    _memoryRates = _cloneRates(rates);
    try {
      await saveJsonToFile(_ratesFile, jsonEncode(_memoryRates));
      LocalStorageService.notifyDataChanged();
    } catch (_) {}
  }

  static double lookupRate(
    Map<String, Map<String, double>> rates,
    String workType,
    String garment,
  ) {
    final roleKey = workType.trim().toLowerCase() == 'cutting' ? 'Cutting' : 'Stitching';
    final roleMap = rates[roleKey] ?? {};
    final cleanGarment = garment.trim();
    if (roleMap.containsKey(cleanGarment)) {
      return roleMap[cleanGarment] ?? 0.0;
    }
    final lower = cleanGarment.toLowerCase();
    for (final entry in roleMap.entries) {
      if (entry.key.trim().toLowerCase() == lower) {
        return entry.value;
      }
    }
    final fallbackMap = defaultCommonRates()[roleKey] ?? {};
    for (final entry in fallbackMap.entries) {
      if (entry.key.trim().toLowerCase() == lower) {
        return entry.value;
      }
    }
    return 0.0;
  }

  // -------------------------------------------------------------
  // WORK & ADVANCE ENTRIES
  // -------------------------------------------------------------
  static Future<List<Map<String, dynamic>>> getEntries() async {
    if (_memoryEntries != null) {
      return _memoryEntries!.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    try {
      final raw = await readJsonFromFile(_entriesFile);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _memoryEntries = decoded
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          return _memoryEntries!.map((e) => Map<String, dynamic>.from(e)).toList();
        }
      }
    } catch (_) {}
    _memoryEntries = [];
    return [];
  }

  static Future<void> saveEntries(List<Map<String, dynamic>> entries) async {
    _memoryEntries = entries.map((e) => Map<String, dynamic>.from(e)).toList();
    try {
      await saveJsonToFile(_entriesFile, jsonEncode(_memoryEntries));
      LocalStorageService.notifyDataChanged();
    } catch (_) {}
  }

  static Future<Map<String, dynamic>> saveEntry({
    int? id,
    required int workerId,
    required String date, // YYYY-MM-DD
    required String workType, // 'Cutting' | 'Stitching' | 'Daily' | 'Advance'
    String garment = '',
    int quantity = 0,
    double rate = 0.0,
    double advance = 0.0,
    String note = '',
    String attendance = '', // 'Full Day' | 'Half Day' | 'Absent'
    double dayUnits = 0.0, // 1.0 | 0.5 | 0.0
    double extraCharges = 0.0,
    String extraChargesReason = '',
  }) async {
    final entries = await getEntries();
    int finalId = id ?? 0;
    if (finalId <= 0) {
      int maxId = 0;
      for (final e in entries) {
        final eid = (e['id'] as num?)?.toInt() ?? 0;
        if (eid > maxId) maxId = eid;
      }
      finalId = maxId + 1;
    }

    final cleanWorkType = workType.trim();
    final double baseEarned = cleanWorkType == 'Daily'
        ? (dayUnits > 0 && rate > 0 ? dayUnits * rate : 0.0)
        : (quantity > 0 && rate > 0 ? quantity * rate : 0.0);
    final double cleanExtra = extraCharges > 0 ? extraCharges : 0.0;
    final double earned = baseEarned + cleanExtra;

    final record = <String, dynamic>{
      'id': finalId,
      'worker_id': workerId,
      'date': date.trim(),
      'work_type': cleanWorkType,
      'garment': garment.trim(),
      'quantity': quantity,
      'rate': rate,
      'attendance': attendance.trim(),
      'day_units': dayUnits,
      'base_earned': baseEarned,
      'extra_charges': cleanExtra,
      'extra_charges_reason': extraChargesReason.trim(),
      'earned': earned,
      'advance': advance,
      'note': note.trim(),
      'updated_at': DateTime.now().toIso8601String(),
    };

    final idx = entries.indexWhere((e) => (e['id'] as num?)?.toInt() == finalId);
    if (idx >= 0) {
      record['created_at'] = entries[idx]['created_at'] ?? DateTime.now().toIso8601String();
      entries[idx] = record;
    } else {
      record['created_at'] = DateTime.now().toIso8601String();
      entries.add(record);
    }

    await saveEntries(entries);
    return record;
  }

  static Future<void> deleteEntry(int entryId) async {
    final entries = await getEntries();
    entries.removeWhere((e) => (e['id'] as num?)?.toInt() == entryId);
    await saveEntries(entries);
  }

  // -------------------------------------------------------------
  // CARRY-FORWARD & MONTHLY STATEMENT COMPUTATION
  // -------------------------------------------------------------
  static Future<KarigarMonthlyStatement> computeMonthlyStatement({
    required int workerId,
    required int year,
    required int month,
  }) async {
    final allEntries = await getEntries();
    final monthPrefix = '$year-${month.toString().padLeft(2, '0')}';

    final workerEntries = allEntries
        .where((e) => (e['worker_id'] as num?)?.toInt() == workerId)
        .toList();

    double prevEarned = 0.0;
    double prevAdvance = 0.0;
    final List<Map<String, dynamic>> currentMonthList = [];

    for (final e in workerEntries) {
      final dateStr = (e['date'] ?? '').toString().trim();
      final ym = dateStr.length >= 7 ? dateStr.substring(0, 7) : '';
      final earned = (e['earned'] as num?)?.toDouble() ?? 0.0;
      final adv = (e['advance'] as num?)?.toDouble() ?? 0.0;

      if (ym.isNotEmpty && ym.compareTo(monthPrefix) < 0) {
        prevEarned += earned;
        prevAdvance += adv;
      } else if (ym == monthPrefix) {
        currentMonthList.add(Map<String, dynamic>.from(e));
      }
    }

    currentMonthList.sort((a, b) {
      final da = (a['date'] ?? '').toString();
      final db = (b['date'] ?? '').toString();
      final cmp = da.compareTo(db);
      if (cmp != 0) return cmp;
      final ida = (a['id'] as num?)?.toInt() ?? 0;
      final idb = (b['id'] as num?)?.toInt() ?? 0;
      return ida.compareTo(idb);
    });

    final double openingNet = prevEarned - prevAdvance;
    double running = openingNet;
    int monthPieces = 0;
    double monthEarned = 0.0;
    double monthAdvance = 0.0;

    for (int i = 0; i < currentMonthList.length; i++) {
      final e = currentMonthList[i];
      final qty = (e['quantity'] as num?)?.toInt() ?? 0;
      final earned = (e['earned'] as num?)?.toDouble() ?? 0.0;
      final adv = (e['advance'] as num?)?.toDouble() ?? 0.0;
      monthPieces += qty;
      monthEarned += earned;
      monthAdvance += adv;
      running += (earned - adv);
      e['running_balance'] = running;
      currentMonthList[i] = e;
    }

    final double closingNet = openingNet + monthEarned - monthAdvance;

    return KarigarMonthlyStatement(
      workerId: workerId,
      year: year,
      month: month,
      openingNet: openingNet,
      entries: currentMonthList,
      monthPieces: monthPieces,
      monthEarned: monthEarned,
      monthAdvance: monthAdvance,
      closingNet: closingNet,
    );
  }

  static Future<Map<String, dynamic>> computeWorkerOverallSummary(int workerId) async {
    final allEntries = await getEntries();
    double totalEarned = 0.0;
    double totalAdvance = 0.0;
    int totalPieces = 0;
    String lastDate = '';

    for (final e in allEntries) {
      if ((e['worker_id'] as num?)?.toInt() != workerId) continue;
      final earned = (e['earned'] as num?)?.toDouble() ?? 0.0;
      final adv = (e['advance'] as num?)?.toDouble() ?? 0.0;
      final qty = (e['quantity'] as num?)?.toInt() ?? 0;
      final dateStr = (e['date'] ?? '').toString().trim();
      totalEarned += earned;
      totalAdvance += adv;
      totalPieces += qty;
      if (dateStr.compareTo(lastDate) > 0) {
        lastDate = dateStr;
      }
    }

    return {
      'total_earned': totalEarned,
      'total_advance': totalAdvance,
      'net_balance': totalEarned - totalAdvance,
      'total_pieces': totalPieces,
      'last_date': lastDate,
    };
  }

  /// Computes per-worker daily entry status for a given date ('YYYY-MM-DD')
  /// so the UI can clearly highlight whose daily entry is Done vs Pending.
  static Future<Map<int, Map<String, dynamic>>> computeDailyStatusMap(String dateStr) async {
    final allEntries = await getEntries();
    final Map<int, Map<String, dynamic>> statusMap = {};

    for (final e in allEntries) {
      if ((e['date'] ?? '').toString().trim() != dateStr) continue;
      final wid = (e['worker_id'] as num?)?.toInt() ?? 0;
      if (wid <= 0) continue;

      final current = statusMap[wid] ?? {
        'done': true,
        'count': 0,
        'earned': 0.0,
        'advance': 0.0,
        'pieces': 0,
        'attendance': '',
      };

      current['count'] = (current['count'] as int) + 1;
      current['earned'] = (current['earned'] as double) + ((e['earned'] as num?)?.toDouble() ?? 0.0);
      current['advance'] = (current['advance'] as double) + ((e['advance'] as num?)?.toDouble() ?? 0.0);
      current['pieces'] = (current['pieces'] as int) + ((e['quantity'] as num?)?.toInt() ?? 0);
      final att = (e['attendance'] ?? '').toString().trim();
      if (att.isNotEmpty) {
        current['attendance'] = att;
      }
      statusMap[wid] = current;
    }

    return statusMap;
  }
}
