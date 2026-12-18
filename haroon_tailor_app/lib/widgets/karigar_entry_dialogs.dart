import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../services/karigar_service.dart';
import '../services/local_storage_service.dart';

/// Shared dialog to add or edit a Karigar (Cutting / Stitching worker)
Future<bool?> showKarigarWorkerDialog(
  BuildContext context, {
  Map<String, dynamic>? existingWorker,
}) async {
  final isEditing = existingWorker != null;
  final nameCtrl = TextEditingController(text: (existingWorker?['name'] ?? '').toString());
  final mobileCtrl = TextEditingController(text: (existingWorker?['mobile'] ?? '').toString());
  String selectedRole = (existingWorker?['role'] ?? 'Stitching').toString();
  if (selectedRole != 'Cutting' && selectedRole != 'Stitching') {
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

  if (!context.mounted) return null;
  return await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(
                selectedRole == 'Cutting' ? Icons.content_cut : Icons.checkroom,
                color: const Color(0xFF0F172A),
              ),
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
                  children: ['Stitching', 'Cutting'].map((role) {
                    final selected = selectedRole == role;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(right: role == 'Stitching' ? 8 : 0),
                        child: ChoiceChip(
                          label: SizedBox(
                            width: double.infinity,
                            child: Text(
                              role,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: selected ? Colors.white : Colors.black87,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          selected: selected,
                          selectedColor: role == 'Cutting' ? const Color(0xFF0F766E) : const Color(0xFF1E40AF),
                          onSelected: (_) => setDialogState(() => selectedRole = role),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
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
                await KarigarService.saveWorker(
                  id: existingWorker?['id'] as int?,
                  name: cleanName,
                  mobile: mobileCtrl.text.trim(),
                  role: selectedRole,
                  defaultGarment: defaultGarment,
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

/// Shared modal bottom sheet to record daily Work (Cutting/Stitching) & Advance
/// with automatic pre-filled rates + live calculation + runtime overrides.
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
  if (selectedWorkType != 'Cutting' && selectedWorkType != 'Stitching') {
    selectedWorkType = (initWorker['role'] ?? 'Stitching').toString();
    if (selectedWorkType != 'Cutting' && selectedWorkType != 'Stitching') {
      selectedWorkType = 'Stitching';
    }
  }

  String selectedGarment = (existingEntry?['garment'] ?? initWorker['default_garment'] ?? garments.first).toString().trim();
  if (selectedGarment.isEmpty) {
    selectedGarment = (initWorker['default_garment'] ?? garments.first).toString().trim();
  }
  if (selectedGarment.isEmpty) selectedGarment = garments.first;
  if (!garments.contains(selectedGarment)) garments.add(selectedGarment);

  DateTime selectedDate = initialDate ?? DateTime.now();
  if (existingEntry?['date'] != null) {
    final parsed = DateTime.tryParse(existingEntry!['date'].toString());
    if (parsed != null) selectedDate = parsed;
  }

  final initQty = (existingEntry?['quantity'] as num?)?.toInt() ?? 0;
  final initRate = (existingEntry?['rate'] as num?)?.toDouble() ??
      KarigarService.lookupRate(commonRates, selectedWorkType, selectedGarment);
  final initAdv = (existingEntry?['advance'] as num?)?.toDouble() ?? 0.0;

  final qtyCtrl = TextEditingController(text: initQty > 0 ? initQty.toString() : '');
  final rateCtrl = TextEditingController(text: initRate > 0 ? initRate.toStringAsFixed(0) : '');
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
        final double adv = double.tryParse(advCtrl.text.trim()) ?? 0.0;
        final double earned = qty > 0 && rate > 0 ? qty * rate : 0.0;
        final double currentNet = (workerSummary['net_balance'] as num?)?.toDouble() ?? 0.0;
        final double oldEntryDelta = isEditing
            ? (((existingEntry['earned'] as num?)?.toDouble() ?? 0.0) -
                ((existingEntry['advance'] as num?)?.toDouble() ?? 0.0))
            : 0.0;
        final double projectedBalance = currentNet - oldEntryDelta + (earned - adv);

        void applyAutoRate(String role, String garment) {
          final autoRate = KarigarService.lookupRate(commonRates, role, garment);
          rateCtrl.text = autoRate > 0 ? autoRate.toStringAsFixed(0) : '';
        }

        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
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
                            isEditing ? 'Entry Sudharein' : 'Kaam / Advance Entry',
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
                        // 1. Worker Selection + Date Row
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
                            return DropdownMenuItem(
                              value: wid,
                              child: Text(
                                '${w['name']} ($role${defG.isNotEmpty ? ' • $defG' : ''})',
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
                              if (nextRole != 'Cutting' && nextRole != 'Stitching') {
                                nextRole = 'Stitching';
                              }
                              selectedWorkType = nextRole;
                              final defG = (w['default_garment'] ?? '').toString().trim();
                              if (defG.isNotEmpty) {
                                if (!garments.contains(defG)) garments.add(defG);
                                selectedGarment = defG;
                              }
                              applyAutoRate(selectedWorkType, selectedGarment);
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

                        // 2. Work Type Runtime Toggle + Garment Override
                        Row(
                          children: ['Stitching', 'Cutting'].map((role) {
                            final sel = selectedWorkType == role;
                            return Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(right: role == 'Stitching' ? 8 : 0),
                                child: ChoiceChip(
                                  label: SizedBox(
                                    width: double.infinity,
                                    child: Text(
                                      role,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: sel ? Colors.white : Colors.black87,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  selected: sel,
                                  selectedColor: role == 'Cutting' ? const Color(0xFF0F766E) : const Color(0xFF1E40AF),
                                  onSelected: (_) {
                                    setSheetState(() {
                                      selectedWorkType = role;
                                      applyAutoRate(selectedWorkType, selectedGarment);
                                    });
                                  },
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 12),

                        // Garment Dropdown (default selected, runtime changeable!)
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
                              setSheetState(() {
                                selectedGarment = val;
                                applyAutoRate(selectedWorkType, val);
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 12),

                        // 3. Quantity & Auto Rate Row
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
                        const SizedBox(height: 12),

                        // 4. Advance Paid Field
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

                        // 5. Live Calculation Card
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
                                  const Text('Is Kaam Ki Kamai (Qty × Rate):', style: TextStyle(fontSize: 13)),
                                  Text('Rs. ${earned.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF0F766E))),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Advance / Paid Diya:', style: TextStyle(fontSize: 13)),
                                  Text('Rs. ${adv.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFFD97706))),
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
                        if (qty <= 0 && adv <= 0) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Quantity ya Advance me se kam se kam ek value bharein!'),
                              backgroundColor: Colors.orange,
                            ),
                          );
                          return;
                        }
                        if (qty > 0 && rate <= 0) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Kripya per-piece Rate (Rs.) bharein!'),
                              backgroundColor: Colors.orange,
                            ),
                          );
                          return;
                        }

                        await KarigarService.saveEntry(
                          id: existingEntry?['id'] as int?,
                          workerId: selectedWorkerId,
                          date: DateFormat('yyyy-MM-dd').format(selectedDate),
                          workType: qty > 0 ? selectedWorkType : 'Advance',
                          garment: qty > 0 ? selectedGarment : '',
                          quantity: qty,
                          rate: qty > 0 ? rate : 0.0,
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
