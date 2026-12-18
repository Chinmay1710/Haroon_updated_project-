import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/karigar_service.dart';
import '../services/local_storage_service.dart';
import '../widgets/karigar_entry_dialogs.dart';
import 'karigar_statement_screen.dart';

class KarigarManagementScreen extends StatefulWidget {
  const KarigarManagementScreen({super.key});

  @override
  State<KarigarManagementScreen> createState() => _KarigarManagementScreenState();
}

class _KarigarManagementScreenState extends State<KarigarManagementScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();

  bool _isLoading = true;
  String _roleFilter = 'ALL'; // ALL, Cutting, Stitching
  String _rateRoleTab = 'Stitching';

  List<Map<String, dynamic>> _workers = [];
  Map<int, Map<String, dynamic>> _summaries = {};
  Map<String, Map<String, double>> _commonRates = {};
  List<String> _garmentTypes = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() => _isLoading = true);
    try {
      final workers = await KarigarService.getWorkers();
      final rates = await KarigarService.getCommonRates();
      final garments = await LocalStorageService.getGarmentTypes();
      final Map<int, Map<String, dynamic>> sumMap = {};
      for (final w in workers) {
        final wid = (w['id'] as num?)?.toInt() ?? 0;
        if (wid > 0) {
          sumMap[wid] = await KarigarService.computeWorkerOverallSummary(wid);
        }
      }
      if (mounted) {
        setState(() {
          _workers = workers;
          _summaries = sumMap;
          _commonRates = rates;
          _garmentTypes = garments.isNotEmpty
              ? garments
              : List<String>.from(LocalStorageService.defaultGarmentTypes);
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<Map<String, dynamic>> get _filteredWorkers {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _workers.where((w) {
      final role = (w['role'] ?? 'Stitching').toString();
      if (_roleFilter != 'ALL' && role.toLowerCase() != _roleFilter.toLowerCase()) {
        return false;
      }
      if (q.isNotEmpty) {
        final name = (w['name'] ?? '').toString().toLowerCase();
        final mobile = (w['mobile'] ?? '').toString().toLowerCase();
        final defG = (w['default_garment'] ?? '').toString().toLowerCase();
        return name.contains(q) || mobile.contains(q) || defG.contains(q);
      }
      return true;
    }).toList();
  }

  Future<void> _deleteWorker(Map<String, dynamic> w) async {
    final name = (w['name'] ?? '').toString();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Worker Hatayein?'),
        content: Text('Kya aap "$name" aur uski saari entries delete karna chahte hain?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await KarigarService.deleteWorker((w['id'] as num).toInt());
      _loadAll();
    }
  }

  Future<void> _editCommonRate(String role, String garment, double currentRate) async {
    final ctrl = TextEditingController(text: currentRate > 0 ? currentRate.toStringAsFixed(0) : '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('$role Rate • $garment'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
          decoration: InputDecoration(
            labelText: 'Per Piece Rate (Rs.)',
            prefixText: 'Rs. ',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F172A)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save Rate', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (saved == true) {
      final newVal = double.tryParse(ctrl.text.trim()) ?? 0.0;
      _commonRates[role] ??= {};
      _commonRates[role]![garment] = newVal;
      await KarigarService.saveCommonRates(_commonRates);
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    double totalPayable = 0.0;
    double totalAdvRemaining = 0.0;
    for (final s in _summaries.values) {
      final net = (s['net_balance'] as num?)?.toDouble() ?? 0.0;
      if (net > 0) totalPayable += net;
      if (net < 0) totalAdvRemaining += net.abs();
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: const Text('Workers & Karigar Hisaab', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.add_task, color: Colors.amberAccent),
            tooltip: 'Naya Kaam / Advance Entry',
            onPressed: () async {
              final saved = await showKarigarEntrySheet(context);
              if (saved == true) _loadAll();
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.amberAccent,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(icon: Icon(Icons.groups, size: 19), text: 'Workers & Hisaab'),
            Tab(icon: Icon(Icons.currency_rupee, size: 19), text: 'Common Rate Card'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF0F172A),
        icon: const Icon(Icons.person_add, color: Colors.white),
        label: const Text('+ Naya Worker', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        onPressed: () async {
          final added = await showKarigarWorkerDialog(context);
          if (added == true) _loadAll();
        },
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildWorkersTab(totalPayable, totalAdvRemaining),
                _buildRatesTab(),
              ],
            ),
    );
  }

  Widget _buildWorkersTab(double totalPayable, double totalAdvRemaining) {
    final list = _filteredWorkers;

    return Column(
      children: [
        // 1. Search Bar with X clear button
        Container(
          color: const Color(0xFF0F172A),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Worker naam, mobile ya kapda search karein...',
              hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 13),
              prefixIcon: const Icon(Icons.search, color: Colors.white70),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, color: Colors.white70),
                      tooltip: 'Clear search',
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {});
                      },
                    )
                  : null,
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.12),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
        ),

        // 2. Role Filter Chips + Quick Kaam Entry button
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _roleChip('ALL', 'All (${_workers.length})'),
                      _roleChip('Stitching', 'Stitching'),
                      _roleChip('Cutting', 'Cutting'),
                    ],
                  ),
                ),
              ),
              ElevatedButton.icon(
                icon: const Icon(Icons.add, size: 16, color: Colors.white),
                label: const Text('Kaam / Adv', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () async {
                  final saved = await showKarigarEntrySheet(context);
                  if (saved == true) _loadAll();
                },
              ),
            ],
          ),
        ),

        // 3. Overall Balance Strip
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.blue.shade200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Kul Dena Baaki (Payable)', style: TextStyle(fontSize: 11, color: Color(0xFF475569))),
                      Text(
                        'Rs. ${totalPayable.toStringAsFixed(0)}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.orange.shade200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Advance Bacha Hua', style: TextStyle(fontSize: 11, color: Color(0xFF475569))),
                      Text(
                        'Rs. ${totalAdvRemaining.toStringAsFixed(0)}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFFD97706)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // 4. Workers Cards
        Expanded(
          child: list.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.engineering_outlined, size: 56, color: Colors.grey.shade400),
                      const SizedBox(height: 10),
                      Text(
                        _workers.isEmpty ? 'Abhi koi worker add nahi hai' : 'Koi worker match nahi hua',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Neeche "+ Naya Worker" dabakar Cutting ya Stitching worker jodein.',
                        style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
                  itemCount: list.length,
                  itemBuilder: (ctx, idx) {
                    final w = list[idx];
                    final wid = (w['id'] as num?)?.toInt() ?? 0;
                    final name = (w['name'] ?? '').toString();
                    final role = (w['role'] ?? 'Stitching').toString();
                    final defG = (w['default_garment'] ?? '').toString();
                    final summary = _summaries[wid] ?? {};
                    final net = (summary['net_balance'] as num?)?.toDouble() ?? 0.0;
                    final earned = (summary['total_earned'] as num?)?.toDouble() ?? 0.0;
                    final adv = (summary['total_advance'] as num?)?.toDouble() ?? 0.0;
                    final pcs = (summary['total_pieces'] as num?)?.toInt() ?? 0;

                    return Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: Colors.grey.shade300),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => KarigarStatementScreen(worker: w)),
                          );
                          _loadAll();
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 18,
                                          backgroundColor: role == 'Cutting'
                                              ? const Color(0xFFF0FDFA)
                                              : const Color(0xFFEFF6FF),
                                          child: Icon(
                                            role == 'Cutting' ? Icons.content_cut : Icons.checkroom,
                                            size: 18,
                                            color: role == 'Cutting'
                                                ? const Color(0xFF0F766E)
                                                : const Color(0xFF1E40AF),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                              const SizedBox(height: 2),
                                              Row(
                                                children: [
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: role == 'Cutting'
                                                          ? const Color(0xFF0F766E).withValues(alpha: 0.12)
                                                          : const Color(0xFF1E40AF).withValues(alpha: 0.12),
                                                      borderRadius: BorderRadius.circular(6),
                                                    ),
                                                    child: Text(
                                                      role,
                                                      style: TextStyle(
                                                        fontSize: 10.5,
                                                        fontWeight: FontWeight.bold,
                                                        color: role == 'Cutting'
                                                            ? const Color(0xFF0F766E)
                                                            : const Color(0xFF1E40AF),
                                                      ),
                                                    ),
                                                  ),
                                                  if (defG.isNotEmpty) ...[
                                                    const SizedBox(width: 6),
                                                    Text('Default: $defG', style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700)),
                                                  ],
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  PopupMenuButton<String>(
                                    onSelected: (val) async {
                                      if (val == 'edit') {
                                        final edited = await showKarigarWorkerDialog(context, existingWorker: w);
                                        if (edited == true) _loadAll();
                                      } else if (val == 'delete') {
                                        _deleteWorker(w);
                                      }
                                    },
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(value: 'edit', child: Text('Edit Worker')),
                                      PopupMenuItem(value: 'delete', child: Text('Delete Worker', style: TextStyle(color: Colors.red))),
                                    ],
                                  ),
                                ],
                              ),
                              const Divider(height: 16),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('Kamai: ₹${earned.toStringAsFixed(0)} ($pcs pcs)', style: const TextStyle(fontSize: 12, color: Color(0xFF0F766E), fontWeight: FontWeight.w600)),
                                      Text('Advance: ₹${adv.toStringAsFixed(0)}', style: const TextStyle(fontSize: 12, color: Color(0xFFD97706), fontWeight: FontWeight.w600)),
                                    ],
                                  ),
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: net >= 0 ? const Color(0xFFEFF6FF) : const Color(0xFFFEF2F2),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(
                                            color: net >= 0 ? const Color(0xFF93C5FD) : const Color(0xFFFCA5A5),
                                          ),
                                        ),
                                        child: Text(
                                          net.abs() < 0.01
                                              ? 'Clear: ₹0'
                                              : (net > 0
                                                  ? 'Due: ₹${net.toStringAsFixed(0)}'
                                                  : 'Adv: ₹${net.abs().toStringAsFixed(0)}'),
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                            color: net >= 0 ? const Color(0xFF1E40AF) : const Color(0xFFDC2626),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                          minimumSize: Size.zero,
                                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          side: const BorderSide(color: Color(0xFF0F172A)),
                                        ),
                                        onPressed: () async {
                                          final saved = await showKarigarEntrySheet(
                                            context,
                                            initialWorkerId: wid,
                                          );
                                          if (saved == true) _loadAll();
                                        },
                                        child: const Text('+ Entry', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildRatesTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: ['Stitching', 'Cutting'].map((role) {
              final sel = _rateRoleTab == role;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: role == 'Stitching' ? 10 : 0),
                  child: ElevatedButton.icon(
                    icon: Icon(
                      role == 'Cutting' ? Icons.content_cut : Icons.checkroom,
                      size: 18,
                      color: sel ? Colors.white : Colors.black87,
                    ),
                    label: Text(
                      '$role Common Rates',
                      style: TextStyle(
                        color: sel ? Colors.white : Colors.black87,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: sel
                          ? (role == 'Cutting' ? const Color(0xFF0F766E) : const Color(0xFF1E40AF))
                          : Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: sel ? Colors.transparent : Colors.grey.shade300),
                      ),
                    ),
                    onPressed: () => setState(() => _rateRoleTab = role),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '$_rateRoleTab karne wale sabhi workers ke liye ye common rate apply hoga. Entry karte time apne-aap rate aa jayega.',
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 88),
            itemCount: _garmentTypes.length,
            itemBuilder: (ctx, idx) {
              final garment = _garmentTypes[idx];
              final rate = KarigarService.lookupRate(_commonRates, _rateRoleTab, garment);
              return Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: Colors.grey.shade300),
                ),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFF0F172A).withValues(alpha: 0.08),
                    child: Icon(
                      _rateRoleTab == 'Cutting' ? Icons.content_cut : Icons.checkroom,
                      size: 18,
                      color: const Color(0xFF0F172A),
                    ),
                  ),
                  title: Text(garment, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                    rate > 0 ? 'Rate: Rs. ${rate.toStringAsFixed(0)} / piece' : 'Rate set nahi hai',
                    style: TextStyle(color: Colors.grey.shade700, fontSize: 12.5),
                  ),
                  trailing: TextButton.icon(
                    icon: const Icon(Icons.edit, size: 17),
                    label: const Text('Edit'),
                    onPressed: () => _editCommonRate(_rateRoleTab, garment, rate),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _roleChip(String val, String label) {
    final sel = _roleFilter == val;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: sel,
        selectedColor: const Color(0xFF0F172A),
        backgroundColor: Colors.white,
        labelStyle: TextStyle(
          color: sel ? Colors.white : Colors.black87,
          fontWeight: sel ? FontWeight.bold : FontWeight.normal,
          fontSize: 12,
        ),
        onSelected: (_) => setState(() => _roleFilter = val),
      ),
    );
  }
}
