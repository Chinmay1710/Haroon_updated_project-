import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';
import '../services/karigar_service.dart';
import '../services/local_storage_service.dart';
import '../utils/phone_utils.dart';
import 'new_order_screen.dart';
import 'order_details_screen.dart';
import 'receipt_print_screen.dart';
import 'stitching_slip_print_screen.dart';

class DeliveryAlertInfo {
  final bool isOverdue;
  final int diffDays;
  final String label;
  final Color bgColor;
  final Color textColor;
  final Color borderColor;
  final IconData icon;

  const DeliveryAlertInfo({
    required this.isOverdue,
    required this.diffDays,
    required this.label,
    required this.bgColor,
    required this.textColor,
    required this.borderColor,
    required this.icon,
  });
}

class OrdersScreen extends StatefulWidget {
  final String initialStatus;
  final VoidCallback? onOrderStatusChanged;
  const OrdersScreen({
    super.key,
    this.initialStatus = 'ALL',
    this.onOrderStatusChanged,
  });

  @override
  State<OrdersScreen> createState() => OrdersScreenState();
}

class OrdersScreenState extends State<OrdersScreen> {
  bool _isLoading = true;
  List<dynamic> _allOrders = [];
  List<dynamic> _filteredOrders = [];
  late String _selectedStatus;
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _listScrollCtrl = ScrollController();
  final ScrollController _chipScrollCtrl = ScrollController();
  bool _isSelectMode = false;
  bool _isBulkDelivering = false;
  final Set<int> _selectedOrderIds = {};

  int _safeId(dynamic val) {
    if (val is int) return val;
    if (val is num) return val.toInt();
    if (val != null) return int.tryParse(val.toString()) ?? 0;
    return 0;
  }

  int _extractBillNumber(dynamic o) {
    if (o is! Map) return 0;
    final onum = (o['order_number'] ?? '').toString();
    final matches = RegExp(r'\d+').allMatches(onum);
    if (matches.isNotEmpty) {
      final lastDigits = matches.last.group(0);
      if (lastDigits != null) {
        final bNum = int.tryParse(lastDigits);
        if (bNum != null && bNum > 0) return bNum;
      }
    }
    return _safeId(o['id']);
  }

  int _resolveOrderId(dynamic o) {
    if (o is! Map) return 0;
    final id = _safeId(o['id']);
    if (id > 0) return id;
    return _extractBillNumber(o);
  }

  void switchToAllOrders() {
    if (mounted) {
      setState(() {
        _selectedStatus = 'ALL';
        _applyFilter();
      });
    }
  }

  void reloadOrders() {
    _loadOrders();
  }

  @override
  void initState() {
    super.initState();
    _selectedStatus = widget.initialStatus;
    _loadOrders();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _listScrollCtrl.dispose();
    _chipScrollCtrl.dispose();
    super.dispose();
  }

  bool _isOrderSelectable(dynamic o) {
    if (o is! Map) return false;
    final status = (o['status'] ?? '').toString();
    return status != 'DELIVERED' && status != 'CANCELLED' && _resolveOrderId(o) > 0;
  }

  void _toggleSelectMode() {
    setState(() {
      _isSelectMode = !_isSelectMode;
      if (!_isSelectMode) _selectedOrderIds.clear();
    });
  }

  void _toggleOrderSelection(int orderId) {
    if (orderId <= 0) return;
    setState(() {
      if (_selectedOrderIds.contains(orderId)) {
        _selectedOrderIds.remove(orderId);
      } else {
        _selectedOrderIds.add(orderId);
      }
    });
  }

  void _selectAllVisible() {
    final selectableIds = _filteredOrders
        .where(_isOrderSelectable)
        .map((o) => _resolveOrderId(o))
        .where((id) => id > 0)
        .toSet();
    setState(() {
      if (_selectedOrderIds.length == selectableIds.length && selectableIds.isNotEmpty) {
        _selectedOrderIds.clear();
      } else {
        _selectedOrderIds
          ..clear()
          ..addAll(selectableIds);
      }
    });
  }

  Future<void> _handleBulkDeliver() async {
    if (_selectedOrderIds.isEmpty || _isBulkDelivering) return;

    final selectedOrders = _deduplicateOrders(_allOrders).where((o) {
      final id = _resolveOrderId(o);
      return _selectedOrderIds.contains(id) && _isOrderSelectable(o);
    }).toList();
    if (selectedOrders.isEmpty) return;

    final totalDue = selectedOrders.fold<double>(
      0.0,
      (sum, o) {
        double rem = double.tryParse((o['remaining_amount'] ?? 0).toString()) ?? 0.0;
        if (rem <= 0.01) {
          final tot = double.tryParse((o['total_amount'] ?? 0).toString()) ?? 0.0;
          final adv = double.tryParse((o['advance_amount'] ?? 0).toString()) ?? 0.0;
          final disc = double.tryParse((o['discount'] ?? 0).toString()) ?? 0.0;
          if (tot > (adv + disc)) rem = tot - (adv + disc);
        }
        return sum + rem;
      },
    );
    final balCurrency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.done_all, color: Color(0xFF059669)),
            const SizedBox(width: 8),
            Expanded(child: Text('${selectedOrders.length} Orders Deliver?')),
          ],
        ),
        content: Text(
          totalDue > 0
              ? 'Kya aap selected ${selectedOrders.length} orders ko direct DELIVERED & FULL PAID mark karna chahte hain?\n\nBaqaya ${balCurrency.format(totalDue)} bhi Paid maan liya jayega aur orders Delivered list & history me dikhenge.'
              : 'Kya aap selected ${selectedOrders.length} orders ko direct DELIVERED mark karna chahte hain?\n\nOrders seedha Delivered list & history me dikhenge.',
          style: const TextStyle(fontSize: 14),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF059669)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes, Deliver & Paid', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _isBulkDelivering = true);
    int deliveredCount = 0;
    try {
      final paidAmountsById = <int, double>{};
      final deliveredBills = <String>{};
      for (final o in selectedOrders) {
        final oid = _resolveOrderId(o);
        final billNo = (o['order_number'] ?? '').toString().trim();
        if (oid > 0) {
          double dueAmount = double.tryParse((o['remaining_amount'] ?? 0).toString()) ?? 0.0;
          final tot = double.tryParse((o['total_amount'] ?? 0).toString()) ?? 0.0;
          final adv = double.tryParse((o['advance_amount'] ?? 0).toString()) ?? 0.0;
          final disc = double.tryParse((o['discount'] ?? 0).toString()) ?? 0.0;
          if (dueAmount <= 0.01 && tot > (adv + disc)) {
            dueAmount = tot - (adv + disc);
          }

          // 1. Assume full remaining payment received from customer
          if (dueAmount > 0.01) {
            await ApiService.createPayment(
              orderId: oid,
              orderNumber: billNo,
              amount: dueAmount,
              paymentMethod: 'Cash',
              sendWhatsapp: false,
            );
          }

          // 2. Directly mark order as DELIVERED (skipping Cut Done / Complete)
          await ApiService.updateOrderStatus(
            orderId: oid,
            orderNumber: billNo,
            status: 'DELIVERED',
            sendWhatsapp: false,
          );
          paidAmountsById[oid] = dueAmount;
          if (billNo.isNotEmpty) deliveredBills.add(billNo.toLowerCase());
          deliveredCount++;
        }
      }
      if (mounted) {
        final nowIso = DateTime.now().toIso8601String();
        setState(() {
          for (final ord in _allOrders) {
            if (ord is! Map) continue;
            final ordId = _resolveOrderId(ord);
            final ordBill = (ord['order_number'] ?? '').toString().trim().toLowerCase();
            final matchedByBill = ordBill.isNotEmpty && deliveredBills.contains(ordBill);
            final matchedById = paidAmountsById.containsKey(ordId);
            if (matchedByBill || matchedById) {
              final settled = paidAmountsById[ordId] ?? 0.0;
              final curAdv = double.tryParse((ord['advance_amount'] ?? 0).toString()) ?? 0.0;
              ord['advance_amount'] = curAdv + settled;
              ord['remaining_amount'] = 0.0;
              ord['status'] = 'DELIVERED';
              ord['delivered_at'] = nowIso;
              ord['updated_at'] = nowIso;
            }
          }
          _isSelectMode = false;
          _selectedOrderIds.clear();
          _isBulkDelivering = false;
          _selectedStatus = 'DELIVERED';
          _applyFilter();
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_chipScrollCtrl.hasClients) {
            _chipScrollCtrl.animateTo(
              _chipScrollCtrl.position.maxScrollExtent,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
            );
          }
          if (_listScrollCtrl.hasClients) {
            _listScrollCtrl.jumpTo(0);
          }
        });
        widget.onOrderStatusChanged?.call();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$deliveredCount orders DELIVERED & Full Paid mark ho gaye!'),
            backgroundColor: const Color(0xFF059669),
          ),
        );
        _loadOrders(showLoading: false);
      }
    } catch (err) {
      if (mounted) {
        setState(() => _isBulkDelivering = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Bulk deliver error: $err'), backgroundColor: Colors.red),
        );
      }
    }
  }

  List<dynamic> _deduplicateOrders(List<dynamic> rawOrders) {
    final seen = <String>{};
    final result = <dynamic>[];
    for (final o in rawOrders) {
      if (o is! Map) continue;
      final billNo = (o['order_number'] ?? '').toString().trim().toLowerCase();
      final id = _resolveOrderId(o);
      final key = billNo.isNotEmpty ? 'bill:$billNo' : 'id:$id';
      if (seen.add(key)) {
        result.add(o);
      }
    }
    return result;
  }

  Future<void> _loadOrders({bool showLoading = true}) async {
    // 1. Instant local cache load (0 milliseconds delay!)
    final cached = await LocalStorageService.getCachedOrders();
    if (cached != null && mounted) {
      setState(() {
        _allOrders = _deduplicateOrders(cached);
        _applyFilter();
        _isLoading = false;
      });
    } else if (showLoading && _allOrders.isEmpty) {
      setState(() => _isLoading = true);
    }

    // 2. Fetch fresh updates from server in background
    try {
      final orders = await ApiService.getAllOrders();
      if (mounted) {
        setState(() {
          _allOrders = _deduplicateOrders(orders);
          _applyFilter();
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        if (_allOrders.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to load orders: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  int get _incompleteCount => _allOrders.where((o) {
        final status = (o['status'] ?? '').toString();
        return status != 'DELIVERED' && status != 'STITCHING_COMPLETE' && status != 'CANCELLED';
      }).length;

  int get _cuttingCompleteCount => _allOrders.where((o) {
        if (o is! Map || o['is_cut'] != true) return false;
        final status = (o['status'] ?? '').toString();
        return status != 'STITCHING_COMPLETE' && status != 'DELIVERED' && status != 'CANCELLED';
      }).length;

  int get _deliveredCount => _allOrders.where((o) {
        if (o is! Map) return false;
        return (o['status'] ?? '').toString() == 'DELIVERED';
      }).length;

  String _formatCutDate(dynamic cutAt) {
    if (cutAt == null) return '';
    final str = cutAt.toString().trim();
    if (str.isEmpty) return '';
    final dt = DateTime.tryParse(str);
    if (dt == null) return '';
    final d = dt.toLocal();
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    final yy = (d.year % 100).toString().padLeft(2, '0');
    return '$dd/$mm/$yy';
  }

  DeliveryAlertInfo? _getDeliveryAlert(Map o) {
    final status = (o['status'] ?? '').toString();
    if (status == 'DELIVERED' || status == 'CANCELLED' || status == 'STITCHING_COMPLETE') {
      return null;
    }

    final delivStr = o['delivery_date']?.toString();
    if (delivStr == null || delivStr.trim().isEmpty) {
      return null;
    }

    final dDate = DateTime.tryParse(delivStr.split('T')[0]);
    if (dDate == null) return null;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final targetDate = DateTime(dDate.year, dDate.month, dDate.day);
    final diffDays = targetDate.difference(today).inDays;

    if (diffDays < 0) {
      final lateDays = -diffDays;
      return DeliveryAlertInfo(
        isOverdue: true,
        diffDays: diffDays,
        label: lateDays == 1 ? 'OVERDUE (1 Din Late)' : 'OVERDUE ($lateDays Din Late)',
        bgColor: const Color(0xFFFEE2E2),
        textColor: const Color(0xFFDC2626),
        borderColor: const Color(0xFFEF4444),
        icon: Icons.error_rounded,
      );
    } else if (diffDays == 0) {
      return const DeliveryAlertInfo(
        isOverdue: false,
        diffDays: 0,
        label: 'DELIVERY AAJ HAI (Today)',
        bgColor: Color(0xFFFEE2E2),
        textColor: Color(0xFFE11D48),
        borderColor: Color(0xFFF43F5E),
        icon: Icons.alarm,
      );
    } else if (diffDays == 1) {
      return const DeliveryAlertInfo(
        isOverdue: false,
        diffDays: 1,
        label: 'DELIVERY KAL HAI (1 Din Bacha)',
        bgColor: Color(0xFFFFF7ED),
        textColor: Color(0xFFEA580C),
        borderColor: Color(0xFFF97316),
        icon: Icons.warning_amber_rounded,
      );
    } else if (diffDays <= 3) {
      return DeliveryAlertInfo(
        isOverdue: false,
        diffDays: diffDays,
        label: '$diffDays Din Mein Delivery',
        bgColor: const Color(0xFFFEFCE8),
        textColor: const Color(0xFFCA8A04),
        borderColor: const Color(0xFFEAB308),
        icon: Icons.hourglass_top_rounded,
      );
    }

    return null;
  }

  void _applyFilter() {
    final q = _searchCtrl.text.trim().toLowerCase();
    _filteredOrders = _allOrders.where((o) {
      final status = (o['status'] ?? '').toString();
      bool matchesStatus = true;
      if (_selectedStatus == 'INCOMPLETE' || _selectedStatus == 'PENDING') {
        matchesStatus = status != 'DELIVERED' && status != 'STITCHING_COMPLETE' && status != 'CANCELLED';
      } else if (_selectedStatus == 'PARTIALLY_COMPLETE') {
        final readyIds = o['ready_item_ids'];
        final hasReadyItems = readyIds is List && readyIds.isNotEmpty;
        matchesStatus = (status == 'PARTIALLY_COMPLETE' || hasReadyItems) &&
            status != 'DELIVERED' &&
            status != 'STITCHING_COMPLETE' &&
            status != 'CANCELLED';
      } else if (_selectedStatus == 'CUTTING_COMPLETE') {
        matchesStatus = o is Map &&
            o['is_cut'] == true &&
            status != 'STITCHING_COMPLETE' &&
            status != 'DELIVERED' &&
            status != 'CANCELLED';
      } else if (_selectedStatus == 'DELIVERED') {
        matchesStatus = status == 'DELIVERED';
      } else if (_selectedStatus == 'ALL') {
        matchesStatus = true;
      }

      if (!matchesStatus) return false;

      if (q.isNotEmpty) {
        final custName = (o['customer_name'] ?? '').toString().toLowerCase();
        final billNo = (o['order_number'] ?? '').toString().toLowerCase();
        final phone = (o['customer_mobile'] ?? '').toString().toLowerCase();
        return custName.contains(q) || billNo.contains(q) || phone.contains(q);
      }
      return true;
    }).toList();
    _filteredOrders = _deduplicateOrders(_filteredOrders);

    // Sort logic:
    // - Incomplete orders: nearest delivery date first (earliest / overdue delivery date at top)
    // - Cutting Complete: most recently cut order at top (cut_at desc)
    // - Partially Complete: most recently updated/partial order at top
    // - Delivered: most recently delivered order at top
    // - All Orders: sorted strictly by Bill Number descending
    DateTime? parseOrderTime(dynamic o, List<String> keys) {
      if (o is! Map) return null;
      for (final k in keys) {
        final v = o[k];
        if (v != null && v.toString().trim().isNotEmpty) {
          final parsed = DateTime.tryParse(v.toString().trim());
          if (parsed != null) return parsed;
        }
      }
      return null;
    }

    _filteredOrders.sort((a, b) {
      if (_selectedStatus == 'INCOMPLETE' || _selectedStatus == 'PENDING') {
        final dStrA = a['delivery_date']?.toString();
        final dStrB = b['delivery_date']?.toString();

        final dateA = (dStrA != null && dStrA.trim().isNotEmpty)
            ? DateTime.tryParse(dStrA.split('T')[0])
            : null;
        final dateB = (dStrB != null && dStrB.trim().isNotEmpty)
            ? DateTime.tryParse(dStrB.split('T')[0])
            : null;

        if (dateA == null && dateB == null) {
          return _extractBillNumber(b).compareTo(_extractBillNumber(a));
        }
        if (dateA == null) return 1;
        if (dateB == null) return -1;

        final comp = dateA.compareTo(dateB);
        if (comp != 0) return comp;
        return _extractBillNumber(b).compareTo(_extractBillNumber(a));
      } else if (_selectedStatus == 'CUTTING_COMPLETE') {
        final tA = parseOrderTime(a, ['cut_at', 'updated_at']);
        final tB = parseOrderTime(b, ['cut_at', 'updated_at']);
        if (tA != null && tB != null) {
          final comp = tB.compareTo(tA);
          if (comp != 0) return comp;
        } else if (tB != null) {
          return 1;
        } else if (tA != null) {
          return -1;
        }
        final comp = _extractBillNumber(b).compareTo(_extractBillNumber(a));
        if (comp != 0) return comp;
        return _safeId(b['id']).compareTo(_safeId(a['id']));
      } else if (_selectedStatus == 'PARTIALLY_COMPLETE') {
        final tA = parseOrderTime(a, ['partial_at', 'updated_at']);
        final tB = parseOrderTime(b, ['partial_at', 'updated_at']);
        if (tA != null && tB != null) {
          final comp = tB.compareTo(tA);
          if (comp != 0) return comp;
        } else if (tB != null) {
          return 1;
        } else if (tA != null) {
          return -1;
        }
        final comp = _extractBillNumber(b).compareTo(_extractBillNumber(a));
        if (comp != 0) return comp;
        return _safeId(b['id']).compareTo(_safeId(a['id']));
      } else if (_selectedStatus == 'DELIVERED') {
        final tA = parseOrderTime(a, ['delivered_at', 'updated_at']);
        final tB = parseOrderTime(b, ['delivered_at', 'updated_at']);
        if (tA != null && tB != null) {
          final comp = tB.compareTo(tA);
          if (comp != 0) return comp;
        } else if (tB != null) {
          return 1;
        } else if (tA != null) {
          return -1;
        }
        final comp = _extractBillNumber(b).compareTo(_extractBillNumber(a));
        if (comp != 0) return comp;
        return _safeId(b['id']).compareTo(_safeId(a['id']));
      } else {
        final comp = _extractBillNumber(b).compareTo(_extractBillNumber(a));
        if (comp != 0) return comp;
        return _safeId(b['id']).compareTo(_safeId(a['id']));
      }
    });
  }

  // 1. COMPLETE BUTTON WITH WHATSAPP CONFIRMATION (Point 2 - Website Flow)
  void _handleComplete(Map<String, dynamic> o) async {
    final orderId = _resolveOrderId(o);
    final billNo = o['order_number'] ?? '#$orderId';
    bool sendWhatsapp = true;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              title: const Text('Mark Stitching Complete?'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Order $billNo ko Stitching Complete mark karein? Iska matlab kapde delivery ke liye tayyar hain.'),
                  const SizedBox(height: 14),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Send WhatsApp Notification', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: const Text('Website jaisa "Kapde tayyar hain" message customer ke WhatsApp par bheja jayega.', style: TextStyle(fontSize: 12)),
                    value: sendWhatsapp,
                    activeColor: const Color(0xFF25D366),
                    onChanged: (val) => setDlgState(() => sendWhatsapp = val ?? true),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F172A)),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Confirm Complete', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirm == true) {
      try {
        await ApiService.updateOrderStatus(
          orderId: orderId,
          status: 'STITCHING_COMPLETE',
          sendWhatsapp: sendWhatsapp,
        );

        if (mounted) {
          final nowIso = DateTime.now().toIso8601String();
          setState(() {
            o['status'] = 'STITCHING_COMPLETE';
            o['completed_at'] = nowIso;
            o['updated_at'] = nowIso;
            for (final ord in _allOrders) {
              if (ord is Map && _resolveOrderId(ord) == orderId) {
                ord['status'] = 'STITCHING_COMPLETE';
                ord['completed_at'] = nowIso;
                ord['updated_at'] = nowIso;
              }
            }
            _applyFilter();
          });
          widget.onOrderStatusChanged?.call();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Order marked as Stitching Complete'), backgroundColor: Colors.green),
          );
        }

        // WhatsApp notification using Settings message template
        if (sendWhatsapp) {
          final phone = (o['customer_mobile'] ?? '').toString();
          final custName = o['customer_name'] ?? 'Grahak';
          final shopSettings = await ApiService.getShopSettings();
          final shopName = shopSettings['shop_name'] ?? 'Haroon Tailor';
          final dynamic itemsRaw = o['items'];
          final String itemsStr = itemsRaw is String
              ? (itemsRaw.isNotEmpty ? itemsRaw : 'Kapde')
              : (itemsRaw is List && itemsRaw.isNotEmpty
                  ? itemsRaw.map((i) => '${i['quantity'] ?? 1} ${i['clothing_type'] ?? 'Kapde'}').join(', ')
                  : 'Kapde');
          final total = (o['total_amount'] as num?)?.toDouble() ?? 0.0;
          final advance = (o['advance_amount'] as num?)?.toDouble() ?? 0.0;
          final remaining = (o['remaining_amount'] as num?)?.toDouble() ?? (total - advance);
          final delivDate = o['delivery_date'] != null
              ? o['delivery_date'].toString().split('T')[0]
              : '-';

          final msg = await PhoneUtils.buildMessage(
            templateKey: 'order_ready',
            customerName: custName,
            orderNumber: billNo,
            garments: itemsStr,
            deliveryDate: delivDate,
            totalAmount: total,
            advanceAmount: advance,
            balanceAmount: remaining,
            shopName: shopName.toString(),
            shopPhone: shopSettings['phone']?.toString() ?? '',
          );

          await PhoneUtils.openWhatsApp(phone, msg);
        }

        _loadOrders(showLoading: false);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to update: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  // 2. PARTIAL BUTTON WITH CHECKBOXES MODAL (Point 1 - Website Flow)
  Future<void> _handlePartial(Map<String, dynamic> o) async {
    final orderId = _resolveOrderId(o);
    final dynamic rawItemsVal = o['raw_items'];
    final dynamic itemsVal = o['items'];

    final List<Map<String, dynamic>> itemList = [];

    if (rawItemsVal is List && rawItemsVal.isNotEmpty) {
      for (int idx = 0; idx < rawItemsVal.length; idx++) {
        final it = rawItemsVal[idx];
        if (it is Map) {
          itemList.add({
            'id': it['id'] ?? (idx + 1),
            'name': (it['name'] ?? 'Item').toString(),
            'is_ready': it['is_ready'] == true || it['status'] == 'READY',
          });
        }
      }
    } else if (itemsVal is List && itemsVal.isNotEmpty) {
      for (int idx = 0; idx < itemsVal.length; idx++) {
        final it = itemsVal[idx];
        if (it is Map) {
          itemList.add({
            'id': it['id'] ?? (idx + 1),
            'name': '${it['clothing_type'] ?? 'Custom Item'} (x${it['quantity'] ?? 1})',
            'is_ready': it['is_ready'] == true || it['status'] == 'READY',
          });
        }
      }
    } else {
      // If raw_items was not in summary list, fetch full order details
      try {
        final details = await ApiService.getOrderDetails(orderId);
        final detItems = details['items'];
        if (detItems is List && detItems.isNotEmpty) {
          for (int idx = 0; idx < detItems.length; idx++) {
            final it = detItems[idx];
            if (it is Map) {
              itemList.add({
                'id': it['id'] ?? (idx + 1),
                'name': '${it['clothing_type'] ?? 'Custom Item'} (x${it['quantity'] ?? 1})',
                'is_ready': it['is_ready'] == true || it['status'] == 'READY',
              });
            }
          }
        }
      } catch (_) {}
    }

    if (itemList.isEmpty) {
      _quickStatusUpdate(orderId, 'PARTIALLY_COMPLETE');
      return;
    }

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final allChecked = itemList.every((i) => i['is_ready'] == true);

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: const [
                  Icon(Icons.checklist, color: Color(0xFFD97706)),
                  SizedBox(width: 8),
                  Text('Partially Complete', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                ],
              ),
              content: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Jo kapde sil kar tayyar hain unhe tick karein:',
                      style: TextStyle(fontSize: 13, color: Colors.blueGrey),
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: itemList.length,
                        itemBuilder: (context, idx) {
                          final item = itemList[idx];
                          final isChecked = item['is_ready'] == true;

                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            decoration: BoxDecoration(
                              color: isChecked ? Colors.amber.shade50 : Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isChecked ? Colors.amber.shade400 : Colors.grey.shade300,
                              ),
                            ),
                            child: CheckboxListTile(
                              title: Text(
                                item['name'],
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: isChecked ? const Color(0xFF0F172A) : Colors.grey.shade800,
                                ),
                              ),
                              value: isChecked,
                              activeColor: const Color(0xFFD97706),
                              onChanged: (val) {
                                setModalState(() {
                                  item['is_ready'] = val ?? false;
                                });
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F172A),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    final readyIds = itemList
                        .where((i) => i['is_ready'] == true)
                        .map((i) => int.tryParse(i['id'].toString()) ?? 0)
                        .where((id) => id > 0)
                        .toList();

                    final newStatus = allChecked
                        ? 'STITCHING_COMPLETE'
                        : (readyIds.isNotEmpty ? 'PARTIALLY_COMPLETE' : 'INCOMPLETE');

                    try {
                      await ApiService.updateOrderStatus(
                        orderId: orderId,
                        status: newStatus,
                        readyItemIds: readyIds,
                      );
                      if (mounted) {
                        final nowIso = DateTime.now().toIso8601String();
                        setState(() {
                          final idx = _allOrders.indexWhere((ord) => _safeId(ord['id']) == orderId);
                          if (idx >= 0) {
                            _allOrders[idx]['status'] = newStatus;
                            _allOrders[idx]['updated_at'] = nowIso;
                            if (newStatus == 'STITCHING_COMPLETE') {
                              _allOrders[idx]['completed_at'] = nowIso;
                            } else if (newStatus == 'PARTIALLY_COMPLETE') {
                              _allOrders[idx]['partial_at'] = nowIso;
                            }
                            _applyFilter();
                          }
                        });
                        widget.onOrderStatusChanged?.call();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              allChecked
                                  ? 'Sabhi kapde tayyar! Stitching Complete marked.'
                                  : (readyIds.isNotEmpty
                                      ? 'Partially Complete marked (${readyIds.length} kapde tayyar)!'
                                      : 'Incomplete status saved.'),
                            ),
                            backgroundColor: Colors.green,
                          ),
                        );
                      }
                      _loadOrders(showLoading: false);
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Update error: $e'), backgroundColor: Colors.red),
                        );
                      }
                    }
                  },
                  child: const Text('Save Status', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _quickStatusUpdate(int orderId, String newStatus) async {
    try {
      await ApiService.updateOrderStatus(orderId: orderId, status: newStatus);
      if (mounted) {
        final nowIso = DateTime.now().toIso8601String();
        setState(() {
          final idx = _allOrders.indexWhere((ord) => _safeId(ord['id']) == orderId);
          if (idx >= 0) {
            _allOrders[idx]['status'] = newStatus;
            _allOrders[idx]['updated_at'] = nowIso;
            if (newStatus == 'STITCHING_COMPLETE') {
              _allOrders[idx]['completed_at'] = nowIso;
            } else if (newStatus == 'PARTIALLY_COMPLETE') {
              _allOrders[idx]['partial_at'] = nowIso;
            } else if (newStatus == 'DELIVERED') {
              _allOrders[idx]['delivered_at'] = nowIso;
            }
            _applyFilter();
          }
        });
        widget.onOrderStatusChanged?.call();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Status updated to $newStatus'), backgroundColor: Colors.green),
        );
      }
      _loadOrders(showLoading: false);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Update failed: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _toggleCutting(Map o) async {
    final orderId = _resolveOrderId(o);
    final bool nextCut = o['is_cut'] != true;
    String? selectedWorker;

    if (!nextCut) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (dCtx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.content_cut, color: Colors.orange, size: 24),
              SizedBox(width: 8),
              Text('Cutting Reverse Karein?'),
            ],
          ),
          content: const Text(
            'Kya aap sachme is order ka Cutting Complete mark reverse (hatana) chahte hain?',
            style: TextStyle(fontSize: 14),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Nahi (Cancel)'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text('Haan, Reverse Karein', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
      if (confirm != true) return;
    } else {
      final workers = await KarigarService.getCuttingWorkerNames();
      if (!mounted) return;
      final picked = await showDialog<String>(
        context: context,
        builder: (dCtx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.content_cut, color: Color(0xFF0F766E), size: 22),
              SizedBox(width: 8),
              Expanded(child: Text('Cutting Worker Chunein', style: TextStyle(fontSize: 17))),
            ],
          ),
          content: workers.isEmpty
              ? const Text(
                  'Workers page me koi Cutting worker add nahi hai. Kya aap bina worker ke Cut Done mark karna chahte hain?',
                  style: TextStyle(fontSize: 14),
                )
              : SizedBox(
                  width: double.maxFinite,
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: workers.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, idx) {
                      final w = workers[idx];
                      return ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xFFF0FDFA),
                          child: Icon(Icons.person, color: Color(0xFF0F766E), size: 20),
                        ),
                        title: Text(w, style: const TextStyle(fontWeight: FontWeight.w600)),
                        trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                        onTap: () => Navigator.pop(dCtx, w),
                      );
                    },
                  ),
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, null),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dCtx, ''),
              child: const Text('Bina Worker Mark Karein', style: TextStyle(color: Color(0xFF0F766E), fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
      if (picked == null) return;
      selectedWorker = picked;
    }

    try {
      await ApiService.updateOrderCutting(orderId: orderId, isCut: nextCut, cutBy: selectedWorker);
      if (mounted) {
        setState(() {
          final idx = _allOrders.indexWhere((item) => _resolveOrderId(item) == orderId);
          if (idx >= 0 && _allOrders[idx] is Map) {
            final nowIso = DateTime.now().toIso8601String();
            final updated = Map<String, dynamic>.from(_allOrders[idx] as Map);
            updated['is_cut'] = nextCut;
            updated['cut_at'] = nextCut ? nowIso : null;
            updated['cut_by'] = nextCut ? (selectedWorker ?? '') : null;
            updated['updated_at'] = nowIso;
            _allOrders[idx] = updated;
          }
          _applyFilter();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(nextCut
                ? ((selectedWorker != null && selectedWorker.isNotEmpty)
                    ? 'Cutting Complete ($selectedWorker) mark ho gaya!'
                    : 'Cutting Complete mark ho gaya!')
                : 'Cutting mark hata diya gaya.'),
            backgroundColor: nextCut ? Colors.teal : Colors.blueGrey,
            duration: const Duration(seconds: 1),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _deleteOrder(Map<String, dynamic> order) async {
    final orderId = _resolveOrderId(order);
    final billNo = order['order_number'] ?? '';

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete Order $billNo?'),
        content: Text(
          'Kya aap sach me order $billNo delete karna chahte hain?\n\n'
          'Yeh bill number agle naye order ke liye dobara reuse hoga.',
        ),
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
      try {
        await ApiService.deleteOrder(orderId);
        if (mounted) {
          widget.onOrderStatusChanged?.call();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Order $billNo delete ho gaya.'), backgroundColor: Colors.red),
          );
        }
        _loadOrders(showLoading: false);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Delete fail: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  void _shareWhatsAppReminder(Map<String, dynamic> order) async {
    final phone = (order['customer_mobile'] ?? '').toString();
    final billNo = order['order_number'] ?? '';
    final custName = order['customer_name'] ?? 'Grahak';
    final remaining = (order['remaining_amount'] as num?)?.toDouble() ?? 0.0;
    final total = (order['total_amount'] as num?)?.toDouble() ?? 0.0;
    final advance = (order['advance_amount'] as num?)?.toDouble() ?? (total - remaining);

    final msg = await PhoneUtils.buildMessage(
      templateKey: 'payment_reminder',
      customerName: custName,
      orderNumber: billNo,
      totalAmount: total,
      advanceAmount: advance,
      balanceAmount: remaining,
    );

    await PhoneUtils.openWhatsApp(phone, msg);
  }

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: 'Rs. ', decimalDigits: 0);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        title: Text(
          _isSelectMode ? '${_selectedOrderIds.length} Selected' : 'Orders Directory',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        leading: _isSelectMode
            ? IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: _toggleSelectMode,
              )
            : null,
        elevation: 0,
        actions: [
          if (_isSelectMode)
            TextButton(
              onPressed: _selectAllVisible,
              child: const Text('Select All', style: TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.bold)),
            )
          else if (_filteredOrders.any(_isOrderSelectable))
            TextButton.icon(
              icon: const Icon(Icons.checklist, color: Colors.amberAccent, size: 20),
              label: const Text('Select', style: TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.bold)),
              onPressed: _toggleSelectMode,
            ),
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white),
            onPressed: _loadOrders,
          ),
        ],
      ),
      bottomNavigationBar: (_isSelectMode && _selectedOrderIds.isNotEmpty)
          ? SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, -2))],
                ),
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: _isBulkDelivering
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Icon(Icons.done_all, color: Colors.white),
                  label: Text(
                    _isBulkDelivering
                        ? 'Delivering...'
                        : 'Deliver Selected (${_selectedOrderIds.length})',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  onPressed: _isBulkDelivering ? null : _handleBulkDeliver,
                ),
              ),
            )
          : null,
      body: Column(
        children: [
          // Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(_applyFilter),
              decoration: InputDecoration(
                hintText: 'Search order number, customer name...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close, color: Colors.grey),
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(_applyFilter);
                        },
                      )
                    : null,
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
              ),
            ),
          ),

          // Status Filter Tabs
          // Status Filter Tabs
          SingleChildScrollView(
            controller: _chipScrollCtrl,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                _buildFilterChip('ALL', 'All Orders'),
                _buildFilterChip('INCOMPLETE', 'Incomplete Orders', count: _incompleteCount),
                _buildFilterChip('CUTTING_COMPLETE', 'Cutting Complete', count: _cuttingCompleteCount),
                _buildFilterChip('PARTIALLY_COMPLETE', 'Partially Complete'),
                _buildFilterChip('DELIVERED', 'Delivered', count: _deliveredCount),
              ],
            ),
          ),

          // Informational sorting note when viewing Incomplete Orders
          if (_selectedStatus == 'INCOMPLETE' || _selectedStatus == 'PENDING')
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.blue.shade200),
              ),
              child: Row(
                children: [
                  Icon(Icons.sort_rounded, size: 16, color: Colors.blue.shade700),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Delivery date nazdeek wale orders pehle dikh rahe hain (Alerts: ≤ 3 din)',
                      style: TextStyle(fontSize: 11, color: Colors.blue.shade900, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),

          // Orders List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _filteredOrders.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.inventory_2_outlined, size: 56, color: Colors.grey.shade400),
                            const SizedBox(height: 12),
                            Text(
                              'Koi orders nahi mile',
                              style: TextStyle(color: Colors.grey.shade600, fontSize: 16, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadOrders,
                        child: Scrollbar(
                          controller: _listScrollCtrl,
                          thumbVisibility: true,
                          interactive: true,
                          thickness: 6,
                          radius: const Radius.circular(8),
                          child: ListView.builder(
                            controller: _listScrollCtrl,
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
                            itemCount: _filteredOrders.length,
                            itemBuilder: (context, idx) {
                              final o = _filteredOrders[idx];
                              final orderId = _resolveOrderId(o);
                              final billNo = o['order_number'] ?? 'Bill-#$orderId';
                              final custName = o['customer_name'] ?? 'Walk-in';
                              final phone = (o['customer_mobile'] ?? '').toString();
                              final status = (o['status'] ?? 'NEW').toString();
                              final total = o['total_amount'] ?? 0;
                              final remaining = o['remaining_amount'] ?? 0;
                              final alert = _getDeliveryAlert(o);
                              final isSelectable = _isOrderSelectable(o);
                              final isSelected = _selectedOrderIds.contains(orderId);

                              return Card(
                                elevation: alert != null ? 2 : 0,
                                margin: const EdgeInsets.only(bottom: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  side: BorderSide(
                                    color: isSelected
                                        ? const Color(0xFF059669)
                                        : (alert != null ? alert.borderColor.withValues(alpha: 0.6) : Colors.grey.shade200),
                                    width: isSelected ? 1.8 : (alert != null ? 1.5 : 1.0),
                                  ),
                                ),
                                color: isSelected
                                    ? const Color(0xFFECFDF5)
                                    : (alert != null ? alert.bgColor.withValues(alpha: 0.25) : Colors.white),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onLongPress: isSelectable
                                      ? () {
                                          if (!_isSelectMode) {
                                            setState(() => _isSelectMode = true);
                                          }
                                          _toggleOrderSelection(orderId);
                                        }
                                      : null,
                                  onTap: () async {
                                    if (_isSelectMode) {
                                      if (isSelectable) {
                                        _toggleOrderSelection(orderId);
                                      }
                                      return;
                                    }
                                    await Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => OrderDetailsScreen(
                                          orderId: orderId,
                                          onOrderUpdated: () {
                                            _loadOrders(showLoading: false);
                                            widget.onOrderStatusChanged?.call();
                                          },
                                        ),
                                      ),
                                    );
                                    _loadOrders(showLoading: false);
                                  },
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      // URGENT ALERT BANNER (If delivery date is <= 3 days or overdue)
                                      if (alert != null)
                                        Container(
                                          margin: const EdgeInsets.only(bottom: 10),
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                          decoration: BoxDecoration(
                                            color: alert.bgColor,
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: alert.borderColor.withValues(alpha: 0.6)),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(alert.icon, size: 14, color: alert.textColor),
                                              const SizedBox(width: 6),
                                              Text(
                                                alert.label,
                                                style: TextStyle(
                                                  color: alert.textColor,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  letterSpacing: 0.2,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),

                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (_isSelectMode && isSelectable)
                                                Padding(
                                                  padding: const EdgeInsets.only(right: 6),
                                                  child: Checkbox(
                                                    value: isSelected,
                                                    activeColor: const Color(0xFF059669),
                                                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                    visualDensity: VisualDensity.compact,
                                                    onChanged: (_) => _toggleOrderSelection(orderId),
                                                  ),
                                                ),
                                              Text(
                                                billNo,
                                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF0F172A)),
                                              ),
                                            ],
                                          ),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (o['is_cut'] == true &&
                                                  status != 'STITCHING_COMPLETE' &&
                                                  status != 'DELIVERED' &&
                                                  status != 'CANCELLED')
                                                Container(
                                                  margin: EdgeInsets.only(
                                                    right: (status == 'NEW' || status == 'INCOMPLETE' || status.isEmpty) ? 0 : 6,
                                                  ),
                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFF0FDFA),
                                                    borderRadius: BorderRadius.circular(14),
                                                    border: Border.all(color: const Color(0xFF0D9488), width: 1.2),
                                                  ),
                                                  child: Column(
                                                    mainAxisSize: MainAxisSize.min,
                                                    crossAxisAlignment: CrossAxisAlignment.end,
                                                    children: [
                                                      Row(
                                                        mainAxisSize: MainAxisSize.min,
                                                        children: [
                                                          const Icon(Icons.content_cut, size: 11, color: Color(0xFF0F766E)),
                                                          const SizedBox(width: 4),
                                                          const Text(
                                                            'Cut Done',
                                                            style: TextStyle(
                                                              color: Color(0xFF0F766E),
                                                              fontSize: 11,
                                                              fontWeight: FontWeight.bold,
                                                            ),
                                                          ),
                                                          if (_formatCutDate(o['cut_at']).isNotEmpty) ...[
                                                            const SizedBox(width: 4),
                                                            Text(
                                                              '(${_formatCutDate(o['cut_at'])})',
                                                              style: const TextStyle(
                                                                color: Color(0xFF0F172A),
                                                                fontSize: 11,
                                                                fontWeight: FontWeight.w800,
                                                              ),
                                                            ),
                                                          ],
                                                        ],
                                                      ),
                                                      if ((o['cut_by'] ?? '').toString().trim().isNotEmpty)
                                                        Padding(
                                                          padding: const EdgeInsets.only(top: 2),
                                                          child: Text(
                                                            'By: ${(o['cut_by'] ?? '').toString().trim()}',
                                                            style: const TextStyle(
                                                              color: Color(0xFF1E293B),
                                                              fontSize: 10.5,
                                                              fontWeight: FontWeight.w700,
                                                            ),
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                              if (!(o['is_cut'] == true &&
                                                  (status == 'NEW' || status == 'INCOMPLETE' || status.isEmpty)))
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                                  decoration: BoxDecoration(
                                                    color: _getStatusColor(status).withValues(alpha: 0.1),
                                                    borderRadius: BorderRadius.circular(20),
                                                  ),
                                                  child: Text(
                                                    status.replaceAll('_', ' '),
                                                    style: TextStyle(
                                                      color: _getStatusColor(status),
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.bold,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        custName,
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                      ),
                                      if (phone.isNotEmpty)
                                        Text(phone, style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
                                      Builder(builder: (context) {
                                        final dynamic itVal = o['items'];
                                        final String itemsDisplay = (itVal is String && itVal.isNotEmpty)
                                            ? itVal
                                            : ((o['items_summary'] ?? '').toString().isNotEmpty
                                                ? (o['items_summary'] ?? '').toString()
                                                : (itVal is List && itVal.isNotEmpty
                                                    ? itVal.map((i) => '${i['quantity'] ?? 1}x ${i['clothing_type'] ?? 'Kapda'}').join(', ')
                                                    : ''));
                                        if (itemsDisplay.isEmpty) return const SizedBox.shrink();
                                        return Padding(
                                          padding: const EdgeInsets.only(top: 3),
                                          child: Text(
                                            itemsDisplay,
                                            style: TextStyle(color: Colors.blueGrey.shade800, fontSize: 13, fontWeight: FontWeight.w600),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        );
                                      }),
                                      if (o['delivery_date'] != null)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 4),
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.event_outlined,
                                                size: 14,
                                                color: alert != null ? alert.textColor : Colors.grey.shade600,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                'Delivery: ${o['delivery_date'].toString().split('T')[0]}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: alert != null ? FontWeight.bold : FontWeight.normal,
                                                  color: alert != null ? alert.textColor : Colors.grey.shade700,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      const Divider(height: 18),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text('Total: ${currency.format(total)}',
                                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                              if (remaining > 0)
                                                Text('Due: ${currency.format(remaining)}',
                                                    style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red, fontSize: 13))
                                              else
                                                const Text('Paid',
                                                    style: TextStyle(fontWeight: FontWeight.bold, color: Colors.green, fontSize: 13)),
                                            ],
                                          ),
                                          // ACTION BUTTONS (Complete, Partial, Print, WhatsApp)
                                          Row(
                                            children: [
                                              // WhatsApp Reminder
                                              IconButton(
                                                icon: const Icon(Icons.chat, color: Color(0xFF25D366), size: 20),
                                                tooltip: 'Send WhatsApp Reminder',
                                                onPressed: () => _shareWhatsAppReminder(o),
                                              ),

                                              // 1-Tap Cutting Complete Toggle
                                              if (status != 'DELIVERED' && status != 'CANCELLED')
                                                Padding(
                                                  padding: const EdgeInsets.only(right: 6),
                                                  child: o['is_cut'] == true
                                                      ? ElevatedButton.icon(
                                                          icon: const Icon(Icons.content_cut, size: 12, color: Colors.white),
                                                          label: const Text('Cut Done',
                                                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white)),
                                                          style: ElevatedButton.styleFrom(
                                                            backgroundColor: Colors.teal,
                                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                            minimumSize: Size.zero,
                                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                          ),
                                                          onPressed: () => _toggleCutting(o),
                                                        )
                                                      : OutlinedButton.icon(
                                                          icon: const Icon(Icons.content_cut, size: 12, color: Colors.teal),
                                                          label: const Text('Cut',
                                                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.teal)),
                                                          style: OutlinedButton.styleFrom(
                                                            side: const BorderSide(color: Colors.teal),
                                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                            minimumSize: Size.zero,
                                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                          ),
                                                          onPressed: () => _toggleCutting(o),
                                                        ),
                                                ),

                                              // Partial Button with Checkbox modal (Point 1)
                                              if (status != 'STITCHING_COMPLETE' && status != 'DELIVERED')
                                                Padding(
                                                  padding: const EdgeInsets.only(right: 6),
                                                  child: OutlinedButton(
                                                    style: OutlinedButton.styleFrom(
                                                      side: const BorderSide(color: Color(0xFFD97706)),
                                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                      minimumSize: Size.zero,
                                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                    ),
                                                    onPressed: () => _handlePartial(o),
                                                    child: const Text('Partial',
                                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFD97706))),
                                                  ),
                                                ),

                                              // Complete Button with WhatsApp toggle (Point 2)
                                              if (status != 'STITCHING_COMPLETE' && status != 'DELIVERED')
                                                Padding(
                                                  padding: const EdgeInsets.only(right: 6),
                                                  child: ElevatedButton(
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: const Color(0xFF0F172A),
                                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                      minimumSize: Size.zero,
                                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                    ),
                                                    onPressed: () => _handleComplete(o),
                                                    child: const Text('Complete',
                                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white)),
                                                  ),
                                                ),

                                              // More actions menu (Print Bill, Stitching Slip, Edit, Delete)
                                              PopupMenuButton<String>(
                                                icon: const Icon(Icons.more_vert, size: 20, color: Colors.blueGrey),
                                                onSelected: (val) {
                                                  if (val == 'receipt') {
                                                    Navigator.push(
                                                      context,
                                                      MaterialPageRoute(
                                                        builder: (_) => ReceiptPrintScreen(orderId: orderId, initialOrder: o),
                                                      ),
                                                    );
                                                  } else if (val == 'slip') {
                                                    Navigator.push(
                                                      context,
                                                      MaterialPageRoute(
                                                        builder: (_) => StitchingSlipPrintScreen(orderId: orderId, initialOrder: o),
                                                      ),
                                                    );
                                                  } else if (val == 'edit') {
                                                    Navigator.push(
                                                      context,
                                                      MaterialPageRoute(
                                                        builder: (_) => NewOrderScreen(
                                                          editOrder: o,
                                                          onOrderUpdated: () {
                                                            _loadOrders();
                                                            widget.onOrderStatusChanged?.call();
                                                          },
                                                        ),
                                                      ),
                                                    );
                                                  } else if (val == 'delete') {
                                                    _deleteOrder(o);
                                                  }
                                                },
                                                itemBuilder: (_) => const [
                                                  PopupMenuItem(
                                                    value: 'receipt',
                                                    child: Row(
                                                      children: [
                                                        Icon(Icons.receipt, size: 18),
                                                        SizedBox(width: 8),
                                                        Text('Print Customer Bill'),
                                                      ],
                                                    ),
                                                  ),
                                                  PopupMenuItem(
                                                    value: 'slip',
                                                    child: Row(
                                                      children: [
                                                        Icon(Icons.content_cut, size: 18),
                                                        SizedBox(width: 8),
                                                        Text('Print Stitching Slip'),
                                                      ],
                                                    ),
                                                  ),
                                                  PopupMenuItem(
                                                    value: 'edit',
                                                    child: Row(
                                                      children: [
                                                        Icon(Icons.edit, size: 18),
                                                        SizedBox(width: 8),
                                                        Text('Edit Order'),
                                                      ],
                                                    ),
                                                  ),
                                                  PopupMenuItem(
                                                    value: 'delete',
                                                    child: Row(
                                                      children: [
                                                        Icon(Icons.delete, color: Colors.red, size: 18),
                                                        SizedBox(width: 8),
                                                        Text('Delete Order', style: TextStyle(color: Colors.red)),
                                                      ],
                                                    ),
                                                  ),
                                                ],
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
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String value, String label, {int? count}) {
    final isSelected = _selectedStatus == value;
    final displayLabel = count != null && count > 0 ? '$label ($count)' : label;

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        avatar: value == 'INCOMPLETE'
            ? Icon(
                Icons.schedule,
                size: 16,
                color: isSelected ? Colors.amberAccent : const Color(0xFFD97706),
              )
            : (value == 'CUTTING_COMPLETE'
                ? Icon(
                    Icons.content_cut,
                    size: 15,
                    color: isSelected ? Colors.tealAccent : Colors.teal,
                  )
                : null),
        label: Text(displayLabel),
        selected: isSelected,
        selectedColor: const Color(0xFF0F172A),
        backgroundColor: Colors.white,
        labelStyle: TextStyle(
          color: isSelected ? Colors.white : Colors.black87,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          fontSize: 12,
        ),
        onSelected: (selected) {
          if (selected) {
            setState(() {
              _selectedStatus = value;
              _applyFilter();
            });
          }
        },
      ),
    );
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'DELIVERED':
        return Colors.green;
      case 'STITCHING_COMPLETE':
        return Colors.blue;
      case 'PARTIALLY_COMPLETE':
        return Colors.orange;
      default:
        return Colors.purple;
    }
  }
}
