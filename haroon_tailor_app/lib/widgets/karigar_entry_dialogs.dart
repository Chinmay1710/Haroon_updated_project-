import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../services/karigar_service.dart';
import '../services/local_storage_service.dart';

/// Shared dialog to add or edit a Karigar (Stitching / Cutting / Daily wage worker)
Future<bool?> showKarigarWorkerDialog(
  BuildContext context, {
  Map<String, dynamic>? existingWorker,
}) async {
  final isEditing = existingWorker != null;
  final nameCtrl = TextEditingController(text: (existingWorker?['name'] ?? '').toString());
  final mobileCtrl = TextEditingController(text: (existingWorker?['mobile'] ?? '').toString());
  final initDailyRate = (existingWorker?['daily_rate'] as num?)?.toDouble() ?? 0.0;
  final dailyRateCtrl = TextEditingController(text: initDailyRate > 0 ? initDailyRate.toStringAsFixed(0) : '');

  String selectedRole = (existingWorker?['role'] ?? 'Stitching').toString();
  if (selectedRole != 'Cutting' && selectedRole != 'Stitching' && selectedRole != 'Daily') {
    selectedRole = 'Stitching';
  }

  final garmentTypes = await LocalStorageService.getGarmentTypes();
  final List<String> garments = garmentTypes.isNotEmpty
      ? List<String>.from(garmentTypes)
      : List<String>.from(LocalStorageService.defaultGarmentTypes);

  String defaultGarment = (existingWorker?['default_garment'] ?? '').toString().trim();
  if (defaultGarment.isEmpty) {
    defaultGarment = garments.first;
  } else if (!garments.contains(defaultGarment)) {
    garments.add(defaultGarment);
  }

  Color roleColor(String r) {
    if (r == 'Cutting') return const Color(0xFF0F766E);
    if (r == 'Daily') return const Color(0xFF7C3AED);
    return const Color(0xFF1E40AF);
  }

  IconData roleIcon(String r) {
    if (r == 'Cutting') return Icons.content_cut;
    if (r == 'Daily') return Icons.today;
    return Icons.checkroom;
  }

  if (!context.mounted) return null;
  return await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(roleIcon(selectedRole), color: const Color(0xFF0F172A)),
              const SizedBox(width: 8),
              Text(isEditing ? 'Worker Update Karein' : 'Naya Worker Jodein'),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: 'Worker Ka Naam *',
                    prefixIcon: const Icon(Icons.person),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: mobileCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: 'Mobile Number (Optional)',
                    prefixIcon: const Icon(Icons.phone),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Kaam Ka Prakar (Work Type)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                Row(
                  children: ['Stitching', 'Cutting', 'Daily'].map((role) {
                    final selected = selectedRole == role;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(right: role != 'Daily' ? 6 : 0),
                        child: ChoiceChip(
                          label: SizedBox(
                            width: double.infinity,
                            child: Text(
                              role == 'Daily' ? 'Daily\n(Attendance)' : role,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: role == 'Daily' ? 10.5 : 12,
                                color: selected ? Colors.white : Colors.black87,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          selected: selected,
                          selectedColor: roleColor(role),
                          onSelected: (_) => setDialogState(() => selectedRole = role),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                if (selectedRole == 'Daily') ...[
                  const Text(
                    'Rozana Dihadi Rate (Full Day ka rate, Half Day apne-aap aadha calculate hoga)',
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: dailyRateCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                    decoration: InputDecoration(
                      labelText: 'Daily Rate / Din (Rs.) *',
                      hintText: 'Jaise: 500',
                      prefixText: 'Rs. ',
                      prefixIcon: const Icon(Icons.currency_rupee),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ] else ...[
                  const Text(
                    'Default Kapda (Entry me apne-aap select hoga, baad me badal sakte hain)',
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: defaultGarment,
                    decoration: InputDecoration(
                      labelText: 'Default Garment',
                      prefixIcon: const Icon(Icons.style),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    items: garments.map((g) => DropdownMenuItem(value: g, child: Text(g))).toList(),
                    onChanged: (val) {
                      if (val != null) setDialogState(() => defaultGarment = val);
                    },
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F172A)),
              onPressed: () async {
                final cleanName = nameCtrl.text.trim();
                if (cleanName.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Worker ka naam dalna zaroori hai!'), backgroundColor: Colors.orange),
                  );
                  return;
                }
                final parsedDaily = double.tryParse(dailyRateCtrl.text.trim()) ?? 0.0;
                if (selectedRole == 'Daily' && parsedDaily <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Kripya Daily Rate (Rs.) bharein!'), backgroundColor: Colors.orange),
                  );
                  return;
                }
                await KarigarService.saveWorker(
                  id: existingWorker?['id'] as int?,
                  name: cleanName,
                  mobile: mobileCtrl.text.trim(),
                  role: selectedRole,
                  defaultGarment: selectedRole == 'Daily' ? '' : defaultGarment,
                  dailyRate: selectedRole == 'Daily' ? parsedDaily : 0.0,
                );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: Text(isEditing ? 'Update' : 'Save Worker', style: const TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    ),
  );
}

/// Shared modal bottom sheet to record daily Work (Cutting / Stitching / Daily Attendance),
/// Extra Charges + Reason, and Advance with automatic live calculation.
Future<bool?> showKarigarEntrySheet(
  BuildContext context, {
  int? initialWorkerId,
  DateTime? initialDate,
  Map<String, dynamic>? existingEntry,
}) async {
  final isEditing = existingEntry != null;
  final workers = await KarigarService.getWorkers();
  if (workers.isEmpty) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pehle kam se kam ek worker add karein!'), backgroundColor: Colors.orange),
      );
    }
    return false;
  }

  final commonRates = await KarigarService.getCommonRates();
  final garmentTypes = await LocalStorageService.getGarmentTypes();
  final List<String> garments = garmentTypes.isNotEmpty
      ? List<String>.from(garmentTypes)
      : List<String>.from(LocalStorageService.defaultGarmentTypes);

  int selectedWorkerId = (existingEntry?['worker_id'] as num?)?.toInt() ??
      initialWorkerId ??
      ((workers.first['id'] as num?)?.toInt() ?? 0);
  if (!workers.any((w) => (w['id'] as num?)?.toInt() == selectedWorkerId)) {
    selectedWorkerId = (workers.first['id'] as num?)?.toInt() ?? 0;
  }

  Map<String, dynamic> findWorker(int id) {
    return workers.firstWhere(
      (w) => (w['id'] as num?)?.toInt() == id,
      orElse: () => workers.first,
    );
  }

  final initWorker = findWorker(selectedWorkerId);
  String selectedWorkType = (existingEntry?['work_type'] ?? initWorker['role'] ?? 'Stitching').toString();
  if (selectedWorkType != 'Cutting' && selectedWorkType != 'Stitching' && selectedWorkType != 'Daily') {
    final fallbackRole = (initWorker['role'] ?? 'Stitching').toString();
    selectedWorkType = (fallbackRole == 'Cutting' || fallbackRole == 'Daily') ? fallbackRole : 'Stitching';
  }

  String selectedGarment = (existingEntry?['garment'] ?? initWorker['default_garment'] ?? garments.first).toString().trim();
  if (selectedGarment.isEmpty) {
    selectedGarment = (initWorker['default_garment'] ?? garments.first).toString().trim();
  }
  if (selectedGarment.isEmpty) selectedGarment = garments.first;
  if (!garments.contains(selectedGarment)) garments.add(selectedGarment);

  String selectedAttendance = (existingEntry?['attendance'] ?? 'Full Day').toString().trim();
  if (selectedAttendance != 'Full Day' && selectedAttendance != 'Half Day' && selectedAttendance != 'Absent') {
    selectedAttendance = 'Full Day';
  }

  double attendanceToUnits(String att) {
    if (att == 'Full Day') return 1.0;
    if (att == 'Half Day') return 0.5;
    return 0.0;
  }

  DateTime selectedDate = initialDate ?? DateTime.now();
  if (existingEntry?['date'] != null) {
    final parsed = DateTime.tryParse(existingEntry!['date'].toString());
    if (parsed != null) selectedDate = parsed;
  }

  final initQty = (existingEntry?['quantity'] as num?)?.toInt() ?? 0;
  double initRate;
  if (existingEntry?['rate'] != null && (existingEntry!['rate'] as num).toDouble() > 0) {
    initRate = (existingEntry['rate'] as num).toDouble();
  } else if (selectedWorkType == 'Daily') {
    initRate = (initWorker['daily_rate'] as num?)?.toDouble() ?? 0.0;
  } else {
    initRate = KarigarService.lookupRate(commonRates, selectedWorkType, selectedGarment);
  }
  final initAdv = (existingEntry?['advance'] as num?)?.toDouble() ?? 0.0;
  final initExtra = (existingEntry?['extra_charges'] as num?)?.toDouble() ?? 0.0;

  final qtyCtrl = TextEditingController(text: initQty > 0 ? initQty.toString() : '');
  final rateCtrl = TextEditingController(text: initRate > 0 ? initRate.toStringAsFixed(0) : '');
  final extraCtrl = TextEditingController(text: initExtra > 0 ? initExtra.toStringAsFixed(0) : '');
  final extraReasonCtrl = TextEditingController(text: (existingEntry?['extra_charges_reason'] ?? '').toString());
  final advCtrl = TextEditingController(text: initAdv > 0 ? initAdv.toStringAsFixed(0) : '');
  final noteCtrl = TextEditingController(text: (existingEntry?['note'] ?? '').toString());

  Map<String, dynamic> workerSummary = await KarigarService.computeWorkerOverallSummary(selectedWorkerId);

  if (!context.mounted) return null;
  return await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        final int qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
        final double rate = double.tryParse(rateCtrl.text.trim()) ?? 0.0;
        final double extra = double.tryParse(extraCtrl.text.trim()) ?? 0.0;
        final double adv = double.tryParse(advCtrl.text.trim()) ?? 0.0;
        final double dayUnits = selectedWorkType == 'Daily' ? attendanceToUnits(selectedAttendance) : 0.0;

        final double baseEarned = selectedWorkType == 'Daily'
            ? (dayUnits > 0 && rate > 0 ? dayUnits * rate : 0.0)
            : (qty > 0 && rate > 0 ? qty * rate : 0.0);
        final double totalEarned = baseEarned + (extra > 0 ? extra : 0.0);

        final double currentNet = (workerSummary['net_balance'] as num?)?.toDouble() ?? 0.0;
        final double oldEntryDelta = isEditing
            ? (((existingEntry['earned'] as num?)?.toDouble() ?? 0.0) -
                ((existingEntry['advance'] as num?)?.toDouble() ?? 0.0))
            : 0.0;
        final double projectedBalance = currentNet - oldEntryDelta + (totalEarned - adv);

        void applyAutoRate(String role, String garment, Map<String, dynamic> worker) {
          if (role == 'Daily') {
            final dr = (worker['daily_rate'] as num?)?.toDouble() ?? 0.0;
            rateCtrl.text = dr > 0 ? dr.toStringAsFixed(0) : '';
          } else {
            final autoRate = KarigarService.lookupRate(commonRates, role, garment);
            rateCtrl.text = autoRate > 0 ? autoRate.toStringAsFixed(0) : '';
          }
        }

        Color chipColor(String r) {
          if (r == 'Cutting') return const Color(0xFF0F766E);
          if (r == 'Daily') return const Color(0xFF7C3AED);
          return const Color(0xFF1E40AF);
        }

        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAFC),
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  decoration: const BoxDecoration(
                    color: Color(0xFF0F172A),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.edit_calendar, color: Colors.white, size: 20),
                          const SizedBox(width: 8),
                          Text(
                            isEditing ? 'Entry Sudharein' : 'Kaam / Attendance & Advance Entry',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white),
                        onPressed: () => Navigator.pop(ctx, false),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 1. Worker Selection
                        DropdownButtonFormField<int>(
                          initialValue: selectedWorkerId,
                          decoration: InputDecoration(
                            labelText: 'Worker Chunein',
                            prefixIcon: const Icon(Icons.person),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          items: workers.map((w) {
                            final wid = (w['id'] as num).toInt();
                            final role = (w['role'] ?? 'Stitching').toString();
                            final defG = (w['default_garment'] ?? '').toString();
                            final dr = (w['daily_rate'] as num?)?.toDouble() ?? 0.0;
                            final sub = role == 'Daily' && dr > 0
                                ? '₹${dr.toStringAsFixed(0)}/day'
                                : defG;
                            return DropdownMenuItem(
                              value: wid,
                              child: Text(
                                '${w['name']} ($role${sub.isNotEmpty ? ' • $sub' : ''})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (val) async {
                            if (val == null) return;
                            final w = findWorker(val);
                            final sum = await KarigarService.computeWorkerOverallSummary(val);
                            setSheetState(() {
                              selectedWorkerId = val;
                              var nextRole = (w['role'] ?? 'Stitching').toString();
                              if (nextRole != 'Cutting' && nextRole != 'Stitching' && nextRole != 'Daily') {
                                nextRole = 'Stitching';
                              }
                              selectedWorkType = nextRole;
                              final defG = (w['default_garment'] ?? '').toString().trim();
                              if (defG.isNotEmpty) {
                                if (!garments.contains(defG)) garments.add(defG);
                                selectedGarment = defG;
                              }
                              applyAutoRate(selectedWorkType, selectedGarment, w);
                              workerSummary = sum;
                            });
                          },
                        ),
                        const SizedBox(height: 12),

                        // Date Selector
                        InkWell(
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: selectedDate,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2035),
                            );
                            if (picked != null) {
                              setSheetState(() => selectedDate = picked);
                            }
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.grey.shade400),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.calendar_today, size: 18, color: Color(0xFF0F172A)),
                                    const SizedBox(width: 10),
                                    Text(
                                      'Date: ${DateFormat('dd/MM/yy (EEE)').format(selectedDate)}',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                    ),
                                  ],
                                ),
                                const Text('Badlein', style: TextStyle(color: Color(0xFF2563EB), fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // 2. Work Type Runtime Toggle
                        Row(
                          children: ['Stitching', 'Cutting', 'Daily'].map((role) {
                            final sel = selectedWorkType == role;
                            return Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(right: role != 'Daily' ? 6 : 0),
                                child: ChoiceChip(
                                  label: SizedBox(
                                    width: double.infinity,
                                    child: Text(
                                      role == 'Daily' ? 'Daily Wage' : role,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: sel ? Colors.white : Colors.black87,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  selected: sel,
                                  selectedColor: chipColor(role),
                                  onSelected: (_) {
                                    final w = findWorker(selectedWorkerId);
                                    setSheetState(() {
                                      selectedWorkType = role;
                                      applyAutoRate(selectedWorkType, selectedGarment, w);
                                    });
                                  },
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 12),

                        // 3A. Attendance selector for Daily worker OR 3B. Garment + Qty for Cutting/Stitching
                        if (selectedWorkType == 'Daily') ...[
                          const Text('Aaj Ki Haziri (Attendance)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          const SizedBox(height: 8),
                          Row(
                            children: ['Full Day', 'Half Day', 'Absent'].map((att) {
                              final sel = selectedAttendance == att;
                              Color attColor = Colors.green.shade700;
                              if (att == 'Half Day') attColor = Colors.orange.shade700;
                              if (att == 'Absent') attColor = Colors.red.shade700;
                              return Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(right: att != 'Absent' ? 6 : 0),
                                  child: ChoiceChip(
                                    label: SizedBox(
                                      width: double.infinity,
                                      child: Text(
                                        att == 'Full Day'
                                            ? 'Full Day'
                                            : (att == 'Half Day' ? 'Half Day' : 'Absent'),
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: sel ? Colors.white : Colors.black87,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    selected: sel,
                                    selectedColor: attColor,
                                    onSelected: (_) => setSheetState(() => selectedAttendance = att),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: rateCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                            decoration: InputDecoration(
                              labelText: 'Daily Rate / Din (Rs.)',
                              prefixText: 'Rs. ',
                              prefixIcon: const Icon(Icons.currency_rupee, size: 18),
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onChanged: (_) => setSheetState(() {}),
                          ),
                        ] else ...[
                          DropdownButtonFormField<String>(
                            key: ValueKey('garment_${selectedWorkerId}_$selectedGarment'),
                            initialValue: selectedGarment,
                            decoration: InputDecoration(
                              labelText: 'Kapda (Runtime Changeable)',
                              prefixIcon: const Icon(Icons.checkroom),
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            items: garments.map((g) => DropdownMenuItem(value: g, child: Text(g))).toList(),
                            onChanged: (val) {
                              if (val != null) {
                                final w = findWorker(selectedWorkerId);
                                setSheetState(() {
                                  selectedGarment = val;
                                  applyAutoRate(selectedWorkType, val, w);
                                });
                              }
                            },
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: qtyCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                  decoration: InputDecoration(
                                    labelText: 'Quantity (Piece)',
                                    hintText: '0',
                                    prefixIcon: const Icon(Icons.tag, size: 18),
                                    filled: true,
                                    fillColor: Colors.white,
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  onChanged: (_) => setSheetState(() {}),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: rateCtrl,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                                  decoration: InputDecoration(
                                    labelText: 'Rate / Piece (Rs.)',
                                    prefixText: 'Rs. ',
                                    filled: true,
                                    fillColor: Colors.white,
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  onChanged: (_) => setSheetState(() {}),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 12),

                        // 4. Extra Charges + Extra Charges Reason (for ALL worker types!)
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                controller: extraCtrl,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                                decoration: InputDecoration(
                                  labelText: 'Extra Charges',
                                  hintText: '0',
                                  prefixText: 'Rs. ',
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                onChanged: (_) => setSheetState(() {}),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                controller: extraReasonCtrl,
                                decoration: InputDecoration(
                                  labelText: 'Extra Charges Reason',
                                  hintText: 'Overtime, Bonus, Kaaj...',
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        // 5. Advance Paid Field
                        TextFormField(
                          controller: advCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                          decoration: InputDecoration(
                            labelText: 'Advance / Payment Diya (Rs.)',
                            hintText: '0 (Agar aaj advance diya ho)',
                            prefixIcon: const Icon(Icons.payments_outlined, color: Color(0xFFD97706)),
                            prefixText: 'Rs. ',
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onChanged: (_) => setSheetState(() {}),
                        ),
                        const SizedBox(height: 12),

                        TextFormField(
                          controller: noteCtrl,
                          decoration: InputDecoration(
                            labelText: 'Note / Bill No (Optional)',
                            hintText: 'Jaise: Urgent shirt, Cash advance...',
                            prefixIcon: const Icon(Icons.notes),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // 6. Live Calculation Card
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFBFDBFE)),
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    selectedWorkType == 'Daily'
                                        ? 'Dihadi Kamai ($selectedAttendance):'
                                        : 'Kaam Ki Kamai (Qty × Rate):',
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                  Text('Rs. ${baseEarned.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF0F766E))),
                                ],
                              ),
                              if (extra > 0) ...[
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('Extra Charges:', style: TextStyle(fontSize: 13)),
                                    Text('+ Rs. ${extra.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF0F766E))),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Advance / Paid Diya:', style: TextStyle(fontSize: 13)),
                                  Text('Rs. ${adv.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFFD97706))),
                                ],
                              ),
                              const Divider(height: 14),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    projectedBalance >= 0 ? 'Naya Net Dena Baaki:' : 'Naya Advance Bacha Hua:',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                  ),
                                  Text(
                                    'Rs. ${projectedBalance.abs().toStringAsFixed(0)}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: projectedBalance >= 0 ? const Color(0xFF1E40AF) : const Color(0xFFDC2626),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, -2))],
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.check, color: Colors.white),
                      label: Text(
                        isEditing ? 'Entry Update Karein' : 'Save Entry',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () async {
                        final isDaily = selectedWorkType == 'Daily';
                        if (!isDaily && qty <= 0 && adv <= 0 && extra <= 0) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Quantity, Extra Charges ya Advance me se kam se kam ek value bharein!'),
                              backgroundColor: Colors.orange,
                            ),
                          );
                          return;
                        }
                        if (!isDaily && qty > 0 && rate <= 0) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Kripya per-piece Rate (Rs.) bharein!'),
                              backgroundColor: Colors.orange,
                            ),
                          );
                          return;
                        }
                        if (isDaily && dayUnits > 0 && rate <= 0) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Kripya Daily Rate (Rs.) bharein!'),
                              backgroundColor: Colors.orange,
                            ),
                          );
                          return;
                        }

                        await KarigarService.saveEntry(
                          id: existingEntry?['id'] as int?,
                          workerId: selectedWorkerId,
                          date: DateFormat('yyyy-MM-dd').format(selectedDate),
                          workType: isDaily
                              ? 'Daily'
                              : (qty > 0 ? selectedWorkType : 'Advance'),
                          garment: (!isDaily && qty > 0) ? selectedGarment : '',
                          quantity: isDaily ? 0 : qty,
                          rate: (isDaily && dayUnits > 0) || (!isDaily && qty > 0) ? rate : 0.0,
                          attendance: isDaily ? selectedAttendance : '',
                          dayUnits: isDaily ? dayUnits : 0.0,
                          extraCharges: extra,
                          extraChargesReason: extraReasonCtrl.text.trim(),
                          advance: adv,
                          note: noteCtrl.text.trim(),
                        );

                        if (ctx.mounted) Navigator.pop(ctx, true);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
