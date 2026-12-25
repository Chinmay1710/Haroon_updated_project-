import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../models/customer.dart';
import '../services/api_service.dart';
import '../services/local_storage_service.dart';
import '../utils/phone_utils.dart';
import '../widgets/measurement_grid.dart';
import '../widgets/custom_measurement_keypad.dart';
import '../utils/io_helper_stub.dart'
    if (dart.library.html) '../utils/io_helper_web.dart'
    if (dart.library.io) '../utils/io_helper_io.dart';
import 'customers_screen.dart';

/// Single garment item draft inside a multi-garment order
class OrderItemDraft {
  String clothingType;
  int quantity;
  double price;
  Map<String, String> measurements;
  String notes;
  List<Uint8List> imageBytesList;
  List<String> imageBase64List;
  String existingImagePath;

  OrderItemDraft({
    this.clothingType = 'Shirt',
    this.quantity = 1,
    this.price = 0.0,
    Map<String, String>? measurements,
    this.notes = '',
    List<Uint8List>? imageBytesList,
    List<String>? imageBase64List,
    this.existingImagePath = '',
  })  : measurements = measurements ?? {},
        imageBytesList = imageBytesList ?? [],
        imageBase64List = imageBase64List ?? [];

  double get total => quantity * price;

  OrderItemDraft copy() {
    return OrderItemDraft(
      clothingType: clothingType,
      quantity: quantity,
      price: price,
      measurements: Map<String, String>.from(measurements),
      notes: notes,
      imageBytesList: List<Uint8List>.from(imageBytesList),
      imageBase64List: List<String>.from(imageBase64List),
      existingImagePath: existingImagePath,
    );
  }

  Map<String, dynamic> toJson() {
    final clean = LocalStorageService.sanitizePhotoList(imageBase64List);
    final nonData = clean.where((s) => !s.startsWith('data:')).toList();
    final nonDataPath = existingImagePath.isNotEmpty
        ? existingImagePath
        : nonData.join(',');
    return {
      'clothing_type': clothingType,
      'quantity': quantity,
      'price': price,
      'measurements': measurements,
      'notes': notes,
      'save_profile': true,
      'image_base64': clean,
      'image_path': nonDataPath.isNotEmpty ? nonDataPath : (clean.isNotEmpty ? clean.first : ''),
    };
  }
}

class NewOrderScreen extends StatefulWidget {
  final Customer? preSelectedCustomer;
  final Map<String, dynamic>? initialMeasurements;
  final String? initialClothingType;
  final Map<String, dynamic>? editOrder;
  final VoidCallback? onOrderCreated;
  final VoidCallback? onOrderUpdated;

  const NewOrderScreen({
    super.key,
    this.preSelectedCustomer,
    this.initialMeasurements,
    this.initialClothingType,
    this.editOrder,
    this.onOrderCreated,
    this.onOrderUpdated,
  });

  @override
  State<NewOrderScreen> createState() => _NewOrderScreenState();
}

class _NewOrderScreenState extends State<NewOrderScreen> {
  Customer? _customer;
  final List<OrderItemDraft> _items = [];

  final TextEditingController _orderNotesCtrl = TextEditingController();
  final TextEditingController _advanceCtrl = TextEditingController();
  final TextEditingController _discountCtrl = TextEditingController();
  final TextEditingController _extraChargesCtrl = TextEditingController();
  final TextEditingController _extraChargesReasonCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  DateTime _deliveryDate = DateTime.now().add(const Duration(days: 7));
  bool _sendWhatsapp = true;
  bool _isSubmitting = false;
  bool _isEditMode = false;
  String _nextBillNo = '';

  // Saved profiles for current customer
  List<dynamic> _savedProfiles = [];

  final ImagePicker _picker = ImagePicker();

  List<String> _garmentTypes = List<String>.from(LocalStorageService.defaultGarmentTypes);

  @override
  void initState() {
    super.initState();
    _loadGarmentTypes();
    _isEditMode = widget.editOrder != null;

    if (_isEditMode) {
      _initEditOrder(widget.editOrder!);
    } else {
      LocalStorageService.getNextBillNumber().then((b) {
        if (mounted) setState(() => _nextBillNo = b);
      });
      if (widget.initialMeasurements != null || widget.initialClothingType != null) {
        final Map<String, String> m = {};
        widget.initialMeasurements?.forEach((k, v) {
          if (v != null && v.toString().trim().isNotEmpty) {
            m[k.toString().trim()] = v.toString().trim();
          }
        });
        final cType = widget.initialClothingType ?? 'Shirt';
        final initialDraft = OrderItemDraft(
          clothingType: cType,
          quantity: 1,
          price: 0.0,
          measurements: m,
        );
        _items.add(initialDraft);
        LocalStorageService.getDefaultRates().then((rates) {
          if (mounted && _items.contains(initialDraft) && initialDraft.price <= 0) {
            final rate = _getRateForGarment(cType, rates);
            if (rate > 0) {
              setState(() => initialDraft.price = rate);
            }
          }
        });
      }

      if (widget.preSelectedCustomer != null) {
        _selectCustomer(widget.preSelectedCustomer!);
      }
    }
  }

  Future<void> _loadGarmentTypes() async {
    final types = await LocalStorageService.getGarmentTypes();
    if (mounted && types.isNotEmpty) {
      setState(() => _garmentTypes = types);
    }
  }

  OrderItemDraft _parseItemDraft(Map it, {double defaultPrice = 0.0}) {
    final Map<String, String> m = {};
    final rawMeas = it['measurements'];
    if (rawMeas is Map) {
      rawMeas.forEach((k, v) {
        if (v != null && v.toString().trim().isNotEmpty) {
          m[k.toString().trim()] = v.toString().trim();
        }
      });
    }

    final List<String> b64 = [];
    if (it['image_base64'] != null) {
      b64.addAll(LocalStorageService.sanitizePhotoList(it['image_base64']));
    }
    if (it['cloth_photos'] != null) {
      b64.addAll(LocalStorageService.sanitizePhotoList(it['cloth_photos']));
    }
    if (it['image_path'] != null || it['photo'] != null || it['image_url'] != null) {
      final p = it['image_path'] ?? it['photo'] ?? it['image_url'];
      b64.addAll(LocalStorageService.sanitizePhotoList(p));
    }
    final cleanPhotos = LocalStorageService.sanitizePhotoList(b64);

    String type = (it['clothing_type'] ?? it['clothingType'] ?? '').toString().trim();
    int qty = int.tryParse((it['quantity'] ?? '').toString()) ?? 1;

    if (type.isEmpty && it['name'] != null) {
      final nameStr = it['name'].toString().trim();
      final match = RegExp(r'^(\d+)\s*(?:x\s*)?(.+)$', caseSensitive: false).firstMatch(nameStr);
      if (match != null) {
        qty = int.tryParse(match.group(1) ?? '1') ?? qty;
        type = match.group(2)?.trim() ?? nameStr;
      } else {
        type = nameStr;
      }
    }
    if (type.isEmpty) type = 'Shirt';

    double price = (it['price'] as num?)?.toDouble() ??
        double.tryParse((it['price'] ?? '').toString()) ??
        defaultPrice;

    return OrderItemDraft(
      clothingType: type,
      quantity: qty,
      price: price,
      measurements: m,
      notes: (it['notes'] ?? '').toString(),
      imageBase64List: cleanPhotos,
      existingImagePath: cleanPhotos.where((s) => !s.startsWith('data:')).join(','),
    );
  }

  List<OrderItemDraft> _parseItemsFromSummary(String summary, double totalAmount) {
    final List<OrderItemDraft> parsed = [];
    final parts = summary.split(',');
    for (var part in parts) {
      final clean = part.trim();
      if (clean.isEmpty) continue;
      final match = RegExp(r'^(\d+)\s*(?:x\s*)?(.+)$', caseSensitive: false).firstMatch(clean);
      if (match != null) {
        final qty = int.tryParse(match.group(1) ?? '1') ?? 1;
        final type = match.group(2)?.trim() ?? 'Shirt';
        parsed.add(OrderItemDraft(clothingType: type, quantity: qty, price: 0.0));
      } else {
        parsed.add(OrderItemDraft(clothingType: clean, quantity: 1, price: 0.0));
      }
    }
    if (parsed.isNotEmpty && totalAmount > 0) {
      int totalQty = parsed.fold(0, (sum, i) => sum + i.quantity);
      if (totalQty > 0) {
        final unitPrice = totalAmount / totalQty;
        for (var it in parsed) {
          it.price = unitPrice;
        }
      }
    }
    return parsed;
  }

  void _populateFromOrderMap(Map<String, dynamic> o) {
    // 1. Bill Number
    final int orderId = o['id'] is num
        ? (o['id'] as num).toInt()
        : int.tryParse(o['id']?.toString() ?? '0') ?? 0;
    final billNo = (o['order_number'] ?? (orderId > 0 ? 'Bill-$orderId' : '')).toString();
    if (billNo.isNotEmpty) {
      _nextBillNo = billNo;
    }

    // 2. Customer
    int custId = o['customer_id'] is num
        ? (o['customer_id'] as num).toInt()
        : int.tryParse(o['customer_id']?.toString() ?? '0') ?? 0;
    String custName = (o['customer_name'] ?? '').toString().trim();
    String custMobile = (o['customer_mobile'] ?? '').toString().trim();
    String custAddress = (o['customer_address'] ?? '').toString().trim();

    if (o['customer'] is Map) {
      final cMap = o['customer'] as Map;
      if (custId == 0 && cMap['id'] != null) {
        custId = cMap['id'] is num ? (cMap['id'] as num).toInt() : int.tryParse(cMap['id'].toString()) ?? 0;
      }
      if (custName.isEmpty && cMap['name'] != null) custName = cMap['name'].toString().trim();
      if (custMobile.isEmpty && cMap['mobile'] != null) custMobile = cMap['mobile'].toString().trim();
      if (custAddress.isEmpty && cMap['address'] != null) custAddress = cMap['address'].toString().trim();
    }

    if (custName.isNotEmpty || custMobile.isNotEmpty) {
      _customer = Customer(
        id: custId,
        name: custName,
        mobile: custMobile,
        address: custAddress,
      );
    }

    // 3. Delivery Date
    final delivStr = (o['delivery_date'] ?? o['deliveryDate'] ?? '').toString().trim();
    if (delivStr.isNotEmpty) {
      try {
        _deliveryDate = DateTime.parse(delivStr.split('T')[0]);
      } catch (_) {}
    }

    // 4. Notes & Financials
    final notes = (o['special_instructions'] ?? o['notes'] ?? '').toString();
    if (notes.isNotEmpty) {
      _orderNotesCtrl.text = notes;
    }

    final adv = (o['advance_amount'] as num?)?.toDouble() ??
        double.tryParse((o['advance_amount'] ?? o['advance'] ?? '').toString()) ??
        0.0;
    if (adv > 0) {
      _advanceCtrl.text = adv == adv.toInt() ? adv.toInt().toString() : adv.toString();
    }

    final disc = (o['discount'] as num?)?.toDouble() ??
        double.tryParse((o['discount'] ?? '').toString()) ??
        0.0;
    if (disc > 0) {
      _discountCtrl.text = disc == disc.toInt() ? disc.toInt().toString() : disc.toString();
    }

    final extra = (o['extra_charges'] as num?)?.toDouble() ??
        double.tryParse((o['extra_charges'] ?? '').toString()) ??
        0.0;
    if (extra > 0) {
      _extraChargesCtrl.text = extra == extra.toInt() ? extra.toInt().toString() : extra.toString();
    }
    final extraReason = (o['extra_charges_reason'] ?? '').toString().trim();
    if (extraReason.isNotEmpty) {
      _extraChargesReasonCtrl.text = extraReason;
    }

    // 5. Garment Items
    dynamic itemsSource = o['items'];
    if (itemsSource is! List || itemsSource.isEmpty) {
      if (o['items_detail'] is List && (o['items_detail'] as List).isNotEmpty) {
        itemsSource = o['items_detail'];
      } else if (o['raw_items'] is List && (o['raw_items'] as List).isNotEmpty) {
        itemsSource = o['raw_items'];
      }
    }

    final double totalAmt = (o['total_amount'] as num?)?.toDouble() ??
        double.tryParse((o['total_amount'] ?? '').toString()) ??
        0.0;

    if (itemsSource is List && itemsSource.isNotEmpty) {
      _items.clear();
      for (var it in itemsSource) {
        if (it is Map) {
          _items.add(_parseItemDraft(it, defaultPrice: totalAmt > 0 && itemsSource.length == 1 ? totalAmt : 0.0));
        }
      }
    } else if (_items.isEmpty) {
      final summaryStr = (o['items_summary'] ?? (o['items'] is String ? o['items'] : '') ?? '').toString().trim();
      if (summaryStr.isNotEmpty) {
        _items.clear();
        _items.addAll(_parseItemsFromSummary(summaryStr, totalAmt));
      }
    }

    if (custId > 0) {
      _loadCustomerProfiles(custId);
    }
  }

  Future<void> _initEditOrder(Map<String, dynamic> initialOrder) async {
    // 1. Immediately populate synchronously from initialOrder so screen is never blank!
    _populateFromOrderMap(initialOrder);
    if (mounted) setState(() {});

    final int orderId = initialOrder['id'] is num
        ? (initialOrder['id'] as num).toInt()
        : int.tryParse(initialOrder['id']?.toString() ?? '0') ?? 0;

    if (orderId <= 0) return;

    // 2. Check cached full details (contains full 24-box naap & photos)
    try {
      final cachedDetail = await LocalStorageService.getCachedOrderDetails(orderId);
      if (cachedDetail != null && cachedDetail.isNotEmpty) {
        _populateFromOrderMap(cachedDetail);
        if (mounted) setState(() {});
      }
    } catch (_) {}

    // 3. If online mode is active, fetch cloud details in background
    if (!await LocalStorageService.isOfflineMode()) {
      try {
        final fullOrder = await ApiService.getOrderDetails(orderId);
        if (fullOrder.isNotEmpty) {
          _populateFromOrderMap(fullOrder);
          if (mounted) setState(() {});
        }
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _orderNotesCtrl.dispose();
    _advanceCtrl.dispose();
    _discountCtrl.dispose();
    _extraChargesCtrl.dispose();
    _extraChargesReasonCtrl.dispose();
    super.dispose();
  }

  void _selectCustomer(Customer cust) async {
    setState(() => _customer = cust);
    _loadCustomerProfiles(cust.id);
  }

  Future<void> _loadCustomerProfiles(int customerId) async {
    try {
      final profiles = await LocalStorageService.getCustomerMeasurementsOffline(customerId);
      if (mounted) {
        setState(() => _savedProfiles = profiles);
      }
    } catch (_) {}
  }

  double get _subtotal => _items.fold(0.0, (sum, i) => sum + i.total);
  double get _extraCharges => double.tryParse(_extraChargesCtrl.text.trim()) ?? 0.0;
  double get _discount => double.tryParse(_discountCtrl.text.trim()) ?? 0.0;
  double get _totalAmount => (_subtotal + _extraCharges - _discount).clamp(0.0, double.infinity);
  double get _advance => double.tryParse(_advanceCtrl.text.trim()) ?? 0.0;
  double get _remainingBalance => (_totalAmount - _advance);

  static double _getRateForGarment(String type, Map<String, double> rates) {
    final clean = type.trim();
    if (rates.containsKey(clean)) {
      return rates[clean] ?? 0.0;
    }
    final lower = clean.toLowerCase();
    for (final entry in rates.entries) {
      if (entry.key.trim().toLowerCase() == lower) {
        return entry.value;
      }
    }
    final fallbacks = {
      'shirt': 400.0,
      'pant': 500.0,
      'kurta': 450.0,
      'pajama': 250.0,
      'safari suit': 1200.0,
      'safari': 1200.0,
      'blazer / coat': 2500.0,
      'coat / blazer': 2500.0,
      'blazer': 2500.0,
      'coat': 2500.0,
      'sherwani': 3500.0,
      'sadri / waistcoat': 800.0,
      'sadri': 800.0,
      'waistcoat': 800.0,
    };
    return fallbacks[lower] ?? 0.0;
  }

  /// Automatically pairs garments based on tailor workflow:
  /// e.g. Shirt -> Pant, Kurta -> Pajama, etc.
  String _suggestNextClothingType() {
    if (_items.isEmpty) {
      return _garmentTypes.isNotEmpty ? _garmentTypes.first : 'Shirt';
    }
    final lastType = _items.last.clothingType.trim().toLowerCase();

    String? target;
    if (lastType.contains('shirt') && !lastType.contains('t-shirt') && !lastType.contains('safari')) {
      target = 'pant';
    } else if (lastType.contains('pant') || lastType.contains('trouser')) {
      final hasShirt = _items.any((i) => i.clothingType.toLowerCase().contains('shirt'));
      target = hasShirt ? 'kurta' : 'shirt';
    } else if (lastType.contains('kurta') || lastType.contains('kudata') || lastType.contains('kurti')) {
      target = 'pajama';
    } else if (lastType.contains('pajama') || lastType.contains('paijama') || lastType.contains('salwar')) {
      final hasKurta = _items.any((i) => i.clothingType.toLowerCase().contains('kurta'));
      target = hasKurta ? 'pant' : 'kurta';
    } else if (lastType.contains('coat') || lastType.contains('blazer')) {
      target = 'pant';
    } else if (lastType.contains('safari')) {
      target = 'pant';
    } else if (lastType.contains('sadri') || lastType.contains('waistcoat')) {
      target = 'kurta';
    }

    if (target != null) {
      for (final g in _garmentTypes) {
        final gLower = g.trim().toLowerCase();
        if (gLower == target ||
            gLower.contains(target) ||
            (target == 'pajama' && (gLower.contains('paijama') || gLower.contains('pyjama')))) {
          return g;
        }
      }
    }

    for (final g in _garmentTypes) {
      if (!_items.any((i) => i.clothingType.trim().toLowerCase() == g.trim().toLowerCase())) {
        return g;
      }
    }

    return _garmentTypes.isNotEmpty ? _garmentTypes.first : 'Shirt';
  }

  // ─── ADD / EDIT GARMENT MODAL (Full 24-box Measurement Grid + Details) ─────
  Future<void> _openGarmentEditor({OrderItemDraft? existingItem, int? index}) async {
    final bool isEditing = existingItem != null;
    final freshTypes = await LocalStorageService.getGarmentTypes();
    final defaultRates = await LocalStorageService.getDefaultRates();
    if (freshTypes.isNotEmpty) {
      _garmentTypes = freshTypes;
    }

    String tempType = existingItem?.clothingType ?? _suggestNextClothingType();
    if (!_garmentTypes.contains(tempType)) {
      _garmentTypes.add(tempType);
    }

    final double configuredRate = _getRateForGarment(tempType, defaultRates);
    final qtyCtrl = TextEditingController(text: (existingItem?.quantity ?? 1).toString());
    final priceCtrl = TextEditingController(
      text: existingItem != null && existingItem.price > 0
          ? existingItem.price.toStringAsFixed(0)
          : (configuredRate > 0 ? configuredRate.toStringAsFixed(0) : ''),
    );
    final notesCtrl = TextEditingController(text: existingItem?.notes ?? '');

    // 24 measurement box controllers
    final Map<String, TextEditingController> tempControllers = {};
    for (int i = 1; i <= 24; i++) {
      final key = 'Box $i';
      tempControllers[key] = TextEditingController(
        text: existingItem?.measurements[key] ?? '',
      );
    }

    // Unified photos list for this garment (Uint8List for new picks, String for existing)
    final List<dynamic> tempPhotos = [];
    if (existingItem != null) {
      if (existingItem.imageBytesList.isNotEmpty) {
        tempPhotos.addAll(existingItem.imageBytesList);
      } else if (existingItem.imageBase64List.isNotEmpty) {
        tempPhotos.addAll(LocalStorageService.sanitizePhotoList(existingItem.imageBase64List));
      } else if (existingItem.existingImagePath.isNotEmpty) {
        tempPhotos.addAll(LocalStorageService.sanitizePhotoList(existingItem.existingImagePath));
      }
    }
    int? activeBoxNum;
    Map<String, List<String>> allClothingNotes = await LocalStorageService.getClothingNotesMap();
    final ScrollController modalScrollCtrl = ScrollController();

    Future<bool> confirmDiscardGarment() async {
      final hasData = tempControllers.values.any((c) => c.text.trim().isNotEmpty) ||
          tempPhotos.isNotEmpty ||
          notesCtrl.text.trim().isNotEmpty;
      if (!hasData) return true;

      final res = await showDialog<bool>(
        context: context,
        builder: (dCtx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 28),
              SizedBox(width: 8),
              Text('Naap Chhodein?'),
            ],
          ),
          content: const Text(
            'Aapka bhara hua naap aur details save nahi hui hain. Kya aap sachme cancel karna chahte hain ya continue rakhna chahte hain?',
            style: TextStyle(fontSize: 14),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Continue (Naap Me Raho)', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text('Cancel (Chhodein)', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
      return res == true;
    }

    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) async {
            if (didPop) return;
            final shouldDiscard = await confirmDiscardGarment();
            if (shouldDiscard && ctx.mounted) {
              Navigator.pop(ctx);
            }
          },
          child: StatefulBuilder(
            builder: (ctx, setEditorState) {
              final qtyVal = int.tryParse(qtyCtrl.text.trim()) ?? 1;
              final priceVal = double.tryParse(priceCtrl.text.trim()) ?? 0.0;
              final itemTotal = qtyVal * priceVal;

              return Padding(
                padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (activeBoxNum != null) {
                      setEditorState(() => activeBoxNum = null);
                    }
                    FocusScope.of(context).unfocus();
                  },
                  child: Container(
                    height: MediaQuery.of(context).size.height * 0.92,
                    decoration: const BoxDecoration(
                      color: Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                    ),
                    child: Column(
                      children: [
                        // Top Drag Handle & Title Bar
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        decoration: const BoxDecoration(
                          color: Color(0xFF0F172A),
                          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.checkroom, color: Colors.white, size: 22),
                                const SizedBox(width: 8),
                                Text(
                                  isEditing ? 'Kapda Sudharein (Edit Garment)' : 'Naya Kapda Jodein (+ Add Garment)',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                              ],
                            ),
                            IconButton(
                              onPressed: () async {
                                final shouldDiscard = await confirmDiscardGarment();
                                if (shouldDiscard && ctx.mounted) {
                                  Navigator.pop(ctx);
                                }
                              },
                              icon: const Icon(Icons.close, color: Colors.white),
                            ),
                          ],
                        ),
                      ),

                      // Form Content Scrollable
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (activeBoxNum != null) {
                              setEditorState(() => activeBoxNum = null);
                            }
                            FocusScope.of(context).unfocus();
                          },
                          child: SingleChildScrollView(
                            controller: modalScrollCtrl,
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                          // 1. Clothing Type & Pricing Row
                          Card(
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(color: Colors.grey.shade300),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Kapde Ka Prakar (Garment Type)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                  const SizedBox(height: 10),
                                  DropdownButtonFormField<String>(
                                    initialValue: tempType,
                                    decoration: InputDecoration(
                                      prefixIcon: const Icon(Icons.style, color: Color(0xFF0F172A)),
                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                    ),
                                    items: _garmentTypes.map((g) => DropdownMenuItem(value: g, child: Text(g))).toList(),
                                    onChanged: (val) {
                                      if (val != null) {
                                        setEditorState(() {
                                          tempType = val;
                                          final defPrice = _getRateForGarment(val, defaultRates);
                                          if (defPrice > 0) {
                                            priceCtrl.text = defPrice.toStringAsFixed(0);
                                          } else {
                                            priceCtrl.text = '';
                                          }
                                        });
                                      }
                                    },
                                  ),
                                  const SizedBox(height: 14),
                                  Row(
                                    children: [
                                      Expanded(
                                        flex: 2,
                                        child: TextFormField(
                                          controller: qtyCtrl,
                                          keyboardType: TextInputType.number,
                                          onTap: () {
                                            if (activeBoxNum != null) {
                                              setEditorState(() => activeBoxNum = null);
                                            }
                                          },
                                          inputFormatters: [
                                            FilteringTextInputFormatter.digitsOnly,
                                            LengthLimitingTextInputFormatter(3),
                                          ],
                                          decoration: InputDecoration(
                                            labelText: 'Quantity (Sankhya)',
                                            prefixIcon: const Icon(Icons.tag, size: 20),
                                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                          ),
                                          onChanged: (_) => setEditorState(() {}),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        flex: 3,
                                        child: TextFormField(
                                          controller: priceCtrl,
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                          onTap: () {
                                            if (activeBoxNum != null) {
                                              setEditorState(() => activeBoxNum = null);
                                            }
                                          },
                                          inputFormatters: [
                                            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                                          ],
                                          decoration: InputDecoration(
                                            labelText: 'Rate / Price (Rs.)',
                                            prefixText: 'Rs. ',
                                            prefixIcon: const Icon(Icons.currency_rupee, size: 20),
                                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                          ),
                                          onChanged: (_) => setEditorState(() {}),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text('$tempType Subtotal:', style: const TextStyle(fontWeight: FontWeight.w600)),
                                        Text('Rs. ${itemTotal.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF0F172A))),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),

                          // 2. Measurement Grid Card (with Old Measurement button)
                          Card(
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(color: Colors.grey.shade300),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text('24 Measurement Boxes', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                          Text('$tempType ke naap darj karein', style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                                        ],
                                      ),
                                      if (_customer != null)
                                        ElevatedButton.icon(
                                          icon: const Icon(Icons.history_edu, size: 16, color: Colors.white),
                                          label: const Text('Purana Naap', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(0xFF2563EB),
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                          ),
                                          onPressed: () async {
                                            final fresh = await LocalStorageService.getCustomerMeasurementsOffline(_customer!.id);
                                            if (fresh.isNotEmpty) {
                                              setEditorState(() => _savedProfiles = fresh);
                                            }
                                            if (_savedProfiles.isEmpty) {
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  const SnackBar(
                                                    content: Text('Is grahak ka koi purana naap record nahi mila.'),
                                                    backgroundColor: Colors.orange,
                                                  ),
                                                );
                                              }
                                              return;
                                            }
                                            _showOldMeasurementsPicker(
                                              onSelect: (vals) {
                                                setEditorState(() {
                                                  vals.forEach((k, v) {
                                                    final key = k.toString().trim();
                                                    final val = (v ?? '').toString().trim();
                                                    if (tempControllers.containsKey(key)) {
                                                      tempControllers[key]!.text = val;
                                                    }
                                                  });
                                                });
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  SnackBar(content: Text('Purana naap $tempType me copy ho gaya!'), backgroundColor: Colors.green),
                                                );
                                              },
                                            );
                                          },
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  MeasurementGrid(
                                    controllers: tempControllers,
                                    activeBoxIndex: activeBoxNum,
                                    onBoxSelected: (box) {
                                      FocusScope.of(context).unfocus();
                                      setEditorState(() => activeBoxNum = box);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),

                          // 3. Photo Attachment Card
                          Card(
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(color: Colors.grey.shade300),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text('Kapde Ki Photo (Attachments)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                      Row(
                                        children: [
                                          IconButton.filledTonal(
                                            icon: const Icon(Icons.camera_alt, size: 18),
                                            tooltip: 'Camera photo',
                                            onPressed: () async {
                                              final picked = await _picker.pickImage(
                                                source: ImageSource.camera,
                                                maxWidth: 1024,
                                                maxHeight: 1024,
                                                imageQuality: 70,
                                              );
                                              if (picked != null) {
                                                final bytes = await picked.readAsBytes();
                                                setEditorState(() {
                                                  tempPhotos.add(bytes);
                                                });
                                              }
                                            },
                                          ),
                                          const SizedBox(width: 8),
                                          IconButton.filledTonal(
                                            icon: const Icon(Icons.photo_library, size: 18),
                                            tooltip: 'Gallery photo',
                                            onPressed: () async {
                                              final picked = await _picker.pickImage(
                                                source: ImageSource.gallery,
                                                maxWidth: 1024,
                                                maxHeight: 1024,
                                                imageQuality: 70,
                                              );
                                              if (picked != null) {
                                                final bytes = await picked.readAsBytes();
                                                setEditorState(() {
                                                  tempPhotos.add(bytes);
                                                });
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  // Show unified attached photos with remove (X) button
                                  if (tempPhotos.isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    const Text('Attached Photos (Hataney ke liye X dabayein):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.blueGrey)),
                                    const SizedBox(height: 6),
                                    SizedBox(
                                      height: 80,
                                      child: ListView.builder(
                                        scrollDirection: Axis.horizontal,
                                        itemCount: tempPhotos.length,
                                        itemBuilder: (ctx, idx) {
                                          final p = tempPhotos[idx];
                                          return Stack(
                                            clipBehavior: Clip.none,
                                            children: [
                                              GestureDetector(
                                                onTap: () => _viewFullImage(p),
                                                child: Container(
                                                  margin: const EdgeInsets.only(right: 12),
                                                  width: 80,
                                                  height: 80,
                                                  decoration: BoxDecoration(
                                                    borderRadius: BorderRadius.circular(10),
                                                    border: Border.all(color: Colors.blue.shade400, width: 2),
                                                  ),
                                                  clipBehavior: Clip.antiAlias,
                                                  child: p is Uint8List
                                                      ? Image.memory(p, fit: BoxFit.cover, width: 80, height: 80)
                                                      : buildSmartImage(p.toString(), fit: BoxFit.cover, width: 80, height: 80),
                                                ),
                                              ),
                                              Positioned(
                                                top: -6,
                                                right: 4,
                                                child: GestureDetector(
                                                  onTap: () {
                                                    setEditorState(() {
                                                      tempPhotos.removeAt(idx);
                                                    });
                                                  },
                                                  child: Container(
                                                    decoration: BoxDecoration(
                                                      color: Colors.red,
                                                      shape: BoxShape.circle,
                                                      border: Border.all(color: Colors.white, width: 2),
                                                      boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                                                    ),
                                                    padding: const EdgeInsets.all(4),
                                                    child: const Icon(Icons.close, size: 14, color: Colors.white),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                  if (tempPhotos.isEmpty)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      child: Text(
                                        'Sample kapda ya design ki photo jodne ke liye camera/gallery button dabayein.',
                                        style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),

                          // 4. Notes for this Garment
                          Card(
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(color: Colors.grey.shade300),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Builder(
                                    builder: (ctx) {
                                      final activeSuggestions = allClothingNotes[tempType] ??
                                          allClothingNotes.entries.firstWhere(
                                            (e) => e.key.toLowerCase() == tempType.toLowerCase(),
                                            orElse: () => MapEntry(tempType, LocalStorageService.defaultClothingNotesMap[tempType] ?? LocalStorageService.defaultNotesSuggestions),
                                          ).value;
                                      return Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('Is Kapde Ki Vishesh Tippani ($tempType Notes)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                          const SizedBox(height: 8),
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text('$tempType Suggestions:',
                                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF64748B))),
                                              InkWell(
                                                onTap: () async {
                                                  final quickAddCtrl = TextEditingController();
                                                  final added = await showDialog<String>(
                                                    context: context,
                                                    builder: (dCtx) => AlertDialog(
                                                      title: Text('Nayi $tempType Note Jodein'),
                                                      content: TextField(
                                                        controller: quickAddCtrl,
                                                        autofocus: true,
                                                        decoration: InputDecoration(
                                                          hintText: 'Jaise: Single Pocket, Slim Fit...',
                                                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                                        ),
                                                      ),
                                                      actions: [
                                                        TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancel')),
                                                        ElevatedButton(
                                                          onPressed: () => Navigator.pop(dCtx, quickAddCtrl.text.trim()),
                                                          child: const Text('Add'),
                                                        ),
                                                      ],
                                                    ),
                                                  );
                                                  if (added != null && added.isNotEmpty) {
                                                    await LocalStorageService.addClothingNoteSuggestion(clothingType: tempType, note: added);
                                                    final refreshed = await LocalStorageService.getClothingNotesMap();
                                                    setEditorState(() {
                                                      allClothingNotes = refreshed;
                                                      final cur = notesCtrl.text.trim();
                                                      if (cur.isEmpty) {
                                                        notesCtrl.text = added;
                                                      } else if (!cur.contains(added)) {
                                                        notesCtrl.text = '$cur, $added';
                                                      }
                                                    });
                                                  }
                                                },
                                                child: const Padding(
                                                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                                  child: Text('+ Add Note', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF2563EB))),
                                                ),
                                              ),
                                            ],
                                          ),
                                          if (activeSuggestions.isNotEmpty) ...[
                                            const SizedBox(height: 6),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: activeSuggestions.map((sugg) {
                                                return ActionChip(
                                                  label: Text(sugg, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF1E293B))),
                                                  backgroundColor: const Color(0xFFEEF2F6),
                                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius: BorderRadius.circular(8),
                                                    side: BorderSide(color: Colors.grey.shade300),
                                                  ),
                                                  onPressed: () {
                                                    setEditorState(() {
                                                      final cur = notesCtrl.text.trim();
                                                      if (cur.isEmpty) {
                                                        notesCtrl.text = sugg;
                                                      } else if (!cur.contains(sugg)) {
                                                        notesCtrl.text = '$cur, $sugg';
                                                      }
                                                    });
                                                  },
                                                );
                                              }).toList(),
                                            ),
                                          ],
                                        ],
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 10),
                                  TextFormField(
                                    controller: notesCtrl,
                                    maxLines: 2,
                                    onTap: () {
                                      if (activeBoxNum != null) {
                                        setEditorState(() => activeBoxNum = null);
                                      }
                                      Future.delayed(const Duration(milliseconds: 300), () {
                                        if (modalScrollCtrl.hasClients) {
                                          modalScrollCtrl.animateTo(
                                            modalScrollCtrl.position.maxScrollExtent,
                                            duration: const Duration(milliseconds: 300),
                                            curve: Curves.easeOut,
                                          );
                                        }
                                      });
                                    },
                                    decoration: InputDecoration(
                                      hintText: 'Jaise: Collar Chinese rahega, single pocket, etc.',
                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ),
                ),

                  // Bottom Actions: Custom Keypad or Save Garment Button
                  if (activeBoxNum != null)
                    CustomMeasurementKeypad(
                      activeBoxNumber: activeBoxNum!,
                      currentValue: tempControllers['Box $activeBoxNum']?.text ?? '',
                      onInsertText: (txt) {
                        final ctrl = tempControllers['Box $activeBoxNum'];
                        if (ctrl != null) {
                          setEditorState(() {
                            ctrl.text = '${ctrl.text}$txt';
                          });
                        }
                      },
                      onBackspace: () {
                        final ctrl = tempControllers['Box $activeBoxNum'];
                        if (ctrl != null && ctrl.text.isNotEmpty) {
                          final val = ctrl.text;
                          String newVal = val.substring(0, val.length - 1);
                          for (final frac in [' 1/4', ' 1/2', ' 3/4', ' .5', '1/4', '1/2', '3/4', '.5']) {
                            if (val.endsWith(frac)) {
                              newVal = val.substring(0, val.length - frac.length);
                              break;
                            }
                          }
                          setEditorState(() {
                            ctrl.text = newVal;
                          });
                        }
                      },
                      onClear: () {
                        final ctrl = tempControllers['Box $activeBoxNum'];
                        if (ctrl != null) {
                          setEditorState(() {
                            ctrl.text = '';
                          });
                        }
                      },
                      onNext: () {
                        setEditorState(() {
                          activeBoxNum = (activeBoxNum! < 24) ? activeBoxNum! + 1 : 1;
                        });
                      },
                      onPrev: () {
                        setEditorState(() {
                          activeBoxNum = (activeBoxNum! > 1) ? activeBoxNum! - 1 : 24;
                        });
                      },
                      onClose: () {
                        setEditorState(() {
                          activeBoxNum = null;
                        });
                      },
                    )
                  else
                    // Bottom Save Garment Button
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        boxShadow: [
                          BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, -4)),
                        ],
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.check, color: Colors.white),
                          label: Text(
                            isEditing ? 'Kapda Update Karein (Rs. ${itemTotal.toStringAsFixed(0)})' : 'Is Kapde Ko Order Me Jodein (Rs. ${itemTotal.toStringAsFixed(0)})',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F172A),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () {
                          final parsedPrice = double.tryParse(priceCtrl.text.trim()) ?? 0.0;
                          final parsedQty = int.tryParse(qtyCtrl.text.trim()) ?? 0;

                          if (parsedQty <= 0) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Quantity kam se kam 1 honi chahiye!'), backgroundColor: Colors.orange),
                            );
                            return;
                          }

                          if (parsedPrice <= 0) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Kripya is kapde ka rate (price) bharein!'), backgroundColor: Colors.orange),
                            );
                            return;
                          }

                          // Gather 24 measurements
                          final Map<String, String> m = {};
                          tempControllers.forEach((k, ctrl) {
                            final txt = ctrl.text.trim();
                            if (txt.isNotEmpty) {
                              m[k] = txt;
                            }
                          });

                          final List<Uint8List> finalBytes = [];
                          final List<String> finalB64 = [];
                          for (var p in tempPhotos) {
                            if (p is Uint8List) {
                              finalBytes.add(p);
                              // Save photo directly to disk so memory & JSON remain tiny
                              final photoRelPath = 'photos/order_${DateTime.now().millisecondsSinceEpoch}_${finalB64.length}.jpg';
                              savePhotoToLocal(filePath: photoRelPath, bytes: p);
                              finalB64.add(photoRelPath);
                            } else if (p is String && p.trim().isNotEmpty) {
                              finalB64.add(p.trim());
                            }
                          }

                          final draft = OrderItemDraft(
                            clothingType: tempType,
                            quantity: parsedQty,
                            price: parsedPrice,
                            measurements: m,
                            notes: notesCtrl.text.trim(),
                            imageBytesList: finalBytes,
                            imageBase64List: finalB64,
                            existingImagePath: finalB64.where((s) => !s.startsWith('data:')).join(','),
                          );

                          setState(() {
                            if (isEditing && index != null) {
                              _items[index] = draft;
                            } else {
                              _items.add(draft);
                            }
                          });

                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('$tempType order me jud gaya!'),
                              backgroundColor: Colors.green,
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
},
);
}

  // Duplicate Garment helper
  void _duplicateGarment(int index) {
    final original = _items[index];
    setState(() {
      _items.add(original.copy());
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${original.clothingType} duplicate ho gaya!'),
        backgroundColor: Colors.blue,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // Delete Garment helper
  void _deleteGarment(int index) {
    final removedName = _items[index].clothingType;
    setState(() {
      _items.removeAt(index);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$removedName order se hata diya gaya'),
        backgroundColor: Colors.orange,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // Helper for picking saved profile inside garment editor
  void _showOldMeasurementsPicker({required Function(Map<String, dynamic>) onSelect}) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        if (_savedProfiles.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Koi purana naap nahi mila.', textAlign: TextAlign.center),
          );
        }

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Purana Naap Chunein', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Color(0xFF0F172A))),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                ],
              ),
              const Divider(height: 20),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _savedProfiles.length,
                  itemBuilder: (context, idx) {
                    final p = _savedProfiles[_savedProfiles.length - 1 - idx];
                    final pName = p['name'] ?? '${p['template_type'] ?? 'Garment'} Profile';
                    final type = p['template_type'] ?? 'Custom';
                    final dateStr = (p['created_at'] ?? '').toString().split('T')[0];
                    final vals = (p['values'] as Map<String, dynamic>?) ?? {};
                    final filledCount = vals.values.where((v) => (v ?? '').toString().trim().isNotEmpty).length;

                    return Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: Colors.grey.shade300),
                      ),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: const Color(0xFF0F172A).withValues(alpha: 0.1),
                          child: const Icon(Icons.straighten, color: Color(0xFF0F172A), size: 20),
                        ),
                        title: Text(pName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        subtitle: Text('$type • $filledCount boxes • $dateStr', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                        trailing: ElevatedButton(
                          onPressed: () {
                            Navigator.pop(ctx);
                            onSelect(vals);
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F172A),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          child: const Text('Use Naap', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _viewFullImage(dynamic imgSource) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            InteractiveViewer(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: imgSource is Uint8List
                    ? Image.memory(imgSource, fit: BoxFit.contain)
                    : buildSmartImage(imgSource.toString(), fit: BoxFit.contain),
              ),
            ),
            IconButton(
              icon: const CircleAvatar(
                backgroundColor: Colors.black54,
                child: Icon(Icons.close, color: Colors.white),
              ),
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        ),
      ),
    );
  }

  // ─── SUBMIT ORDER ──────────────────────────────────────────────────────────
  Future<void> _submitOrder() async {
    if (_customer == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pehle grahak (customer) select karein!'), backgroundColor: Colors.orange),
      );
      return;
    }

    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Kripya kam se kam ek kapda jodein!'), backgroundColor: Colors.orange),
      );
      _openGarmentEditor();
      return;
    }

    if (_discount < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Discount 0 ya usse zyada hona chahiye!'), backgroundColor: Colors.orange),
      );
      return;
    }
    if (_discount > _subtotal) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Discount (Rs. ${_discount.toStringAsFixed(0)}) kul bill (Rs. ${_subtotal.toStringAsFixed(0)}) se zyada nahi ho sakta!'), backgroundColor: Colors.orange),
      );
      return;
    }
    if (_advance < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Advance 0 ya usse zyada hona chahiye!'), backgroundColor: Colors.orange),
      );
      return;
    }
    if (_advance > _totalAmount) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Advance (Rs. ${_advance.toStringAsFixed(0)}) total bill (Rs. ${_totalAmount.toStringAsFixed(0)}) se zyada nahi ho sakta!'), backgroundColor: Colors.orange),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final itemsPayload = _items.map((i) => i.toJson()).toList();

      if (_isEditMode) {
        // UPDATE EXISTING ORDER
        final itemsStr = _items.map((i) => '${i.quantity} ${i.clothingType}').join(', ');
        final allPhotos = <String>[];
        for (var i in _items) {
          allPhotos.addAll(LocalStorageService.sanitizePhotoList(i.imageBase64List));
          if (i.existingImagePath.isNotEmpty) {
            allPhotos.addAll(LocalStorageService.sanitizePhotoList(i.existingImagePath));
          }
        }
        final cleanAllPhotos = LocalStorageService.sanitizePhotoList(allPhotos);

        final int orderIdNum = widget.editOrder!['id'] is num
            ? (widget.editOrder!['id'] as num).toInt()
            : int.tryParse(widget.editOrder!['id']?.toString() ?? '0') ?? 0;

        final updatePayload = {
          'id': orderIdNum,
          'order_number': widget.editOrder!['order_number'] ?? _nextBillNo,
          'customer_id': _customer?.id ?? widget.editOrder!['customer_id'] ?? 0,
          'customer_name': _customer?.name ?? widget.editOrder!['customer_name'] ?? '',
          'customer_mobile': _customer?.mobile ?? widget.editOrder!['customer_mobile'] ?? '',
          'customer_address': _customer?.address ?? widget.editOrder!['customer_address'] ?? '',
          'order_date': widget.editOrder!['order_date'] ?? DateTime.now().toIso8601String().split('T')[0],
          'status': widget.editOrder!['status'] ?? 'NEW',
          'delivery_date': DateFormat('yyyy-MM-dd').format(_deliveryDate),
          'deliveryDate': DateFormat('yyyy-MM-dd').format(_deliveryDate),
          'total_amount': _totalAmount,
          'subtotal': _subtotal,
          'advance': _advance,
          'advance_amount': _advance,
          'discount': _discount,
          'extra_charges': _extraCharges,
          'extra_charges_reason': _extraChargesReasonCtrl.text.trim(),
          'remaining_amount': _remainingBalance < 0 ? 0.0 : _remainingBalance,
          'notes': _orderNotesCtrl.text.trim(),
          'special_instructions': _orderNotesCtrl.text.trim(),
          if (_nextBillNo.isNotEmpty) 'order_number': _nextBillNo,
          'items_summary': itemsStr,
          'cloth_photos': cleanAllPhotos,
          'image_path': cleanAllPhotos.where((p) => !p.startsWith('data:')).isNotEmpty
              ? cleanAllPhotos.where((p) => !p.startsWith('data:')).join(',')
              : (cleanAllPhotos.isNotEmpty ? cleanAllPhotos.first : ''),
          'items': itemsPayload,
          'payments': widget.editOrder!['payments'] ?? [],
        };

        await ApiService.updateOrder(
          orderId: orderIdNum,
          orderPayload: updatePayload,
        );

        if (mounted) {
          setState(() => _isSubmitting = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Order #${widget.editOrder!['order_number'] ?? widget.editOrder!['id']} update ho gaya!'),
              backgroundColor: Colors.green,
            ),
          );
          widget.onOrderUpdated?.call();
          Navigator.pop(context, true);
        }
      } else {
        // CREATE NEW ORDER
        final itemsStr = _items.map((i) => '${i.quantity} ${i.clothingType}').join(', ');
        final allPhotos = <String>[];
        for (var i in _items) {
          allPhotos.addAll(LocalStorageService.sanitizePhotoList(i.imageBase64List));
          if (i.existingImagePath.isNotEmpty) {
            allPhotos.addAll(LocalStorageService.sanitizePhotoList(i.existingImagePath));
          }
        }
        final cleanAllPhotos = LocalStorageService.sanitizePhotoList(allPhotos);
        final payload = {
          'customerId': _customer!.id,
          'customer_id': _customer!.id,
          'customer_name': _customer!.name,
          'customer_mobile': _customer!.mobile,
          'customer_address': _customer!.address,
          'deliveryDate': DateFormat('yyyy-MM-dd').format(_deliveryDate),
          'delivery_date': DateFormat('yyyy-MM-dd').format(_deliveryDate),
          'total_amount': _totalAmount,
          'subtotal': _subtotal,
          'advance': _advance,
          'advance_amount': _advance,
          'discount': _discount,
          'extra_charges': _extraCharges,
          'extra_charges_reason': _extraChargesReasonCtrl.text.trim(),
          'notes': _orderNotesCtrl.text.trim(),
          'special_instructions': _orderNotesCtrl.text.trim(),
          if (_nextBillNo.isNotEmpty) 'order_number': _nextBillNo,
          'items_summary': itemsStr,
          'send_whatsapp': _sendWhatsapp,
          'cloth_photos': cleanAllPhotos,
          'image_path': cleanAllPhotos.where((p) => !p.startsWith('data:')).isNotEmpty
              ? cleanAllPhotos.where((p) => !p.startsWith('data:')).join(',')
              : (cleanAllPhotos.isNotEmpty ? cleanAllPhotos.first : ''),
          'items': itemsPayload,
        };

        final res = await ApiService.createOrder(payload);

        if (mounted) {
          setState(() => _isSubmitting = false);
          final billNo = res['order_number'] ?? '';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Order $billNo safaltapoorvak save ho gaya!'),
              backgroundColor: Colors.green,
            ),
          );

          // WhatsApp notification (safe try-catch so WhatsApp never blocks order save)
          try {
            if (_sendWhatsapp) {
              final shopSettings = await ApiService.getShopSettings();
              final shopName = shopSettings['shop_name'] ?? 'Haroon Tailor';
              final totalAmt = _totalAmount;
              final remainingAmt = _remainingBalance;
              final delivDateStr = DateFormat('dd/MM/yyyy').format(_deliveryDate);

              final msg = await PhoneUtils.formatTemplate('new_order', {
                'customer_name': _customer!.name,
                'order_number': billNo.toString(),
                'garments': itemsStr,
                'total_amount': totalAmt.toStringAsFixed(0),
                'advance_amount': _advance.toStringAsFixed(0),
                'balance_amount': remainingAmt.toStringAsFixed(0),
                'delivery_date': delivDateStr,
                'shop_name': shopName.toString(),
                'shop_phone': shopSettings['phone']?.toString() ?? '',
              });

              await PhoneUtils.openWhatsApp(_customer!.mobile, msg);
            }
          } catch (_) {}

          widget.onOrderCreated?.call();

          if (mounted) {
            Navigator.pop(context, true);
          }
        }
      }
    } catch (e) {
      setState(() => _isSubmitting = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Order save nahi hua: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<bool> _confirmDiscardOrder() async {
    final isDirty = _items.isNotEmpty ||
        _customer != null ||
        _advanceCtrl.text.trim().isNotEmpty ||
        _orderNotesCtrl.text.trim().isNotEmpty ||
        _discountCtrl.text.trim().isNotEmpty;

    if (!isDirty) return true;

    final discard = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 28),
            SizedBox(width: 8),
            Text('Order Chhodein?'),
          ],
        ),
        content: const Text(
          'Aapka bhara hua order aur saare measurements cancel ho jayenge. Kya aap sachme bahar jana chahte hain ya continue rakhna chahte hain?',
          style: TextStyle(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('Continue (Order Me Raho)', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('Bahar Jayein (Cancel)', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    return discard == true;
  }

  @override
  Widget build(BuildContext context) {
    final titleText = _isEditMode
        ? 'Edit Order #${widget.editOrder!['order_number'] ?? widget.editOrder!['id']}'
        : (_nextBillNo.isNotEmpty ? 'Naya Order ($_nextBillNo)' : 'Naya Order Banayein');

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final shouldPop = await _confirmDiscardOrder();
        if (shouldPop && mounted) {
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () async {
              final shouldPop = await _confirmDiscardOrder();
              if (shouldPop && mounted) {
                Navigator.pop(context);
              }
            },
          ),
          title: Text(titleText, style: const TextStyle(fontWeight: FontWeight.bold)),
          backgroundColor: const Color(0xFF0F172A),
          foregroundColor: Colors.white,
        ),
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => FocusScope.of(context).unfocus(),
          child: Scrollbar(
            controller: _scrollCtrl,
            thumbVisibility: true,
            interactive: true,
            thickness: 6,
            radius: const Radius.circular(8),
            notificationPredicate: (n) => n.depth == 0,
            child: SingleChildScrollView(
              controller: _scrollCtrl,
              padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
            // ─── 1. CUSTOMER SELECTION CARD ────────────────────────────────
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: Colors.grey.shade300),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Grahak (Customer) Details',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF0F172A)),
                        ),
                        if (!_isEditMode)
                          TextButton.icon(
                            icon: const Icon(Icons.person_search, size: 18),
                            label: Text(_customer == null ? 'Select Customer' : 'Change'),
                            onPressed: () async {
                              final selected = await Navigator.push<Customer>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const CustomersScreen(isSelectMode: true),
                                ),
                              );
                              if (selected != null) {
                                _selectCustomer(selected);
                              }
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_customer == null)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.blueGrey.shade100),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline, color: Colors.blueGrey),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text('Kripya customer chunein ya naya jodein:'),
                            ),
                            ElevatedButton.icon(
                              icon: const Icon(Icons.person_add, size: 14, color: Colors.white),
                              label: const Text('Add Customer', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF2563EB),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              onPressed: () async {
                                final selected = await Navigator.push<Customer>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const CustomersScreen(isSelectMode: true),
                                  ),
                                );
                                if (selected != null) {
                                  _selectCustomer(selected);
                                }
                              },
                            ),
                          ],
                        ),
                      )
                    else
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: const Color(0xFF0F172A),
                          foregroundColor: Colors.white,
                          child: Text(_customer!.name.isNotEmpty ? _customer!.name[0].toUpperCase() : 'C'),
                        ),
                        title: Text(_customer!.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        subtitle: Text(_customer!.mobile, style: TextStyle(color: Colors.grey.shade700)),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.green.shade50,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.green.shade300),
                          ),
                          child: const Text('Selected', style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // ─── 2. MULTIPLE GARMENTS / KAPDE SECTION ──────────────────────
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: Colors.grey.shade300),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.checkroom, color: Color(0xFF0F172A), size: 22),
                            const SizedBox(width: 8),
                            Text(
                              'Kapde / Garments (${_items.length})',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF0F172A)),
                            ),
                          ],
                        ),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.add, size: 16, color: Colors.white),
                          label: const Text('Kapda Jodein', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF2563EB),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () => _openGarmentEditor(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Empty State or List of Garments
                    if (_items.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.grey.shade200),
                        ),
                        child: Column(
                          children: [
                            const Icon(Icons.checkroom, size: 48, color: Colors.grey),
                            const SizedBox(height: 10),
                            const Text(
                              'Is order me abhi tak koi kapda add nahi hua.',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Kurta, Pant, Shirt ya koi bhi kapda aur uska 24-box naap jodne ke liye niche button dabayein.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                            ),
                            const SizedBox(height: 14),
                            ElevatedButton.icon(
                              icon: const Icon(Icons.add, color: Colors.white),
                              label: const Text('+ Pehla Kapda Jodein', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0F172A),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              onPressed: () => _openGarmentEditor(),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      // List of added garment cards
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (ctx, idx) {
                          final item = _items[idx];
                          final filledBoxes = item.measurements.entries.where((e) => e.value.trim().isNotEmpty).toList();

                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.grey.shade300),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Header: Garment Name & Price
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 18,
                                          backgroundColor: const Color(0xFF0F172A).withValues(alpha: 0.1),
                                          child: const Icon(Icons.style, size: 18, color: Color(0xFF0F172A)),
                                        ),
                                        const SizedBox(width: 10),
                                        Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.clothingType,
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                            ),
                                            Text(
                                              'Qty: ${item.quantity} × Rs. ${item.price.toStringAsFixed(0)}',
                                              style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0F172A).withValues(alpha: 0.08),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        'Rs. ${item.total.toStringAsFixed(0)}',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF0F172A)),
                                      ),
                                    ),
                                  ],
                                ),

                                // Measurement Chips Preview
                                if (filledBoxes.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: filledBoxes.take(8).map((e) {
                                      return Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.grey.shade100,
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: Colors.grey.shade300),
                                        ),
                                        child: Text(
                                          '${e.key}: ${e.value}',
                                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                                        ),
                                      );
                                    }).toList()
                                      ..addAll(filledBoxes.length > 8
                                          ? [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                child: Text('+${filledBoxes.length - 8} more', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                                              )
                                            ]
                                          : []),
                                  ),
                                ],

                                // Photo Thumbnails Preview
                                Builder(
                                  builder: (context) {
                                    final List<dynamic> cardPhotos = [];
                                    if (item.imageBytesList.isNotEmpty) {
                                      cardPhotos.addAll(item.imageBytesList);
                                    } else if (item.imageBase64List.isNotEmpty) {
                                      cardPhotos.addAll(LocalStorageService.sanitizePhotoList(item.imageBase64List));
                                    } else if (item.existingImagePath.isNotEmpty) {
                                      cardPhotos.addAll(LocalStorageService.sanitizePhotoList(item.existingImagePath));
                                    }

                                    if (cardPhotos.isEmpty) return const SizedBox.shrink();

                                    return Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: SizedBox(
                                        height: 44,
                                        child: ListView.builder(
                                          scrollDirection: Axis.horizontal,
                                          itemCount: cardPhotos.length,
                                          itemBuilder: (ctx, pIdx) {
                                            final photo = cardPhotos[pIdx];
                                            return GestureDetector(
                                              onTap: () => _viewFullImage(photo),
                                              child: Container(
                                                margin: const EdgeInsets.only(right: 6),
                                                width: 44,
                                                height: 44,
                                                decoration: BoxDecoration(
                                                  borderRadius: BorderRadius.circular(6),
                                                  border: Border.all(color: Colors.grey.shade300),
                                                ),
                                                child: ClipRRect(
                                                  borderRadius: BorderRadius.circular(6),
                                                  child: photo is Uint8List
                                                      ? Image.memory(photo, fit: BoxFit.cover, width: 44, height: 44)
                                                      : buildSmartImage(
                                                          photo.toString(),
                                                          fit: BoxFit.cover,
                                                          width: 44,
                                                          height: 44,
                                                          errorWidget: const SizedBox.shrink(),
                                                        ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    );
                                  },
                                ),

                                // Notes Preview
                                if (item.notes.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      const Icon(Icons.edit_note, size: 16, color: Colors.blueGrey),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Text(
                                          item.notes,
                                          style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.grey.shade700),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],

                                const Divider(height: 16),

                                // Action Buttons (Edit, Duplicate, Delete)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    TextButton.icon(
                                      icon: const Icon(Icons.edit, size: 16, color: Color(0xFF2563EB)),
                                      label: const Text('Edit', style: TextStyle(color: Color(0xFF2563EB), fontSize: 12, fontWeight: FontWeight.bold)),
                                      onPressed: () => _openGarmentEditor(existingItem: item, index: idx),
                                    ),
                                    const SizedBox(width: 8),
                                    TextButton.icon(
                                      icon: const Icon(Icons.content_copy, size: 16, color: Color(0xFF475569)),
                                      label: const Text('Duplicate', style: TextStyle(color: Color(0xFF475569), fontSize: 12, fontWeight: FontWeight.bold)),
                                      onPressed: () => _duplicateGarment(idx),
                                    ),
                                    const SizedBox(width: 8),
                                    TextButton.icon(
                                      icon: const Icon(Icons.delete_outline, size: 16, color: Colors.red),
                                      label: const Text('Delete', style: TextStyle(color: Colors.red, fontSize: 12, fontWeight: FontWeight.bold)),
                                      onPressed: () => _deleteGarment(idx),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.add_circle_outline, color: Color(0xFF0F172A)),
                        label: const Text('+ Aur Kapda Jodein (+ Add Another Garment)', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold)),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          side: const BorderSide(color: Color(0xFF0F172A), width: 1.5),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () => _openGarmentEditor(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // ─── 3. BILL SUMMARY & ADVANCE PAYMENT ─────────────────────────
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: Colors.grey.shade300),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Bill & Bhugtan (Payment)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 12),

                    // Subtotal Display
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Kul Kapdo Ka Total (Subtotal):', style: TextStyle(fontSize: 14)),
                        Text('Rs. ${_subtotal.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Extra Charges & Reason
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: _extraChargesCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                            ],
                            decoration: InputDecoration(
                              labelText: 'Extra Charges',
                              prefixText: 'Rs. ',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 3,
                          child: TextFormField(
                            controller: _extraChargesReasonCtrl,
                            decoration: InputDecoration(
                              labelText: 'Extra Charges Reason',
                              hintText: 'Jaise: Urgent, Astar, Design...',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Discount & Advance inputs
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _discountCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                            ],
                            decoration: InputDecoration(
                              labelText: 'Chhoot (Discount)',
                              prefixText: 'Rs. ',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _advanceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                            ],
                            decoration: InputDecoration(
                              labelText: 'Advance (Jama Rashi)',
                              prefixText: 'Rs. ',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Total & Remaining Box
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Final Total Bill:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                              Text('Rs. ${_totalAmount.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Color(0xFF0F172A))),
                            ],
                          ),
                          const Divider(height: 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Baqaya (Remaining Balance):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                              Text(
                                'Rs. ${_remainingBalance.toStringAsFixed(0)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                  color: _remainingBalance > 0 ? const Color(0xFFDC2626) : const Color(0xFF16A34A),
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
            const SizedBox(height: 16),

            // ─── 4. DELIVERY DATE & GENERAL NOTES ─────────────────────────
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: Colors.grey.shade300),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Delivery Ki Tareekh Aur Order Notes', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 12),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFF0F172A),
                        child: Icon(Icons.calendar_today, color: Colors.white, size: 20),
                      ),
                      title: const Text('Delivery Date', style: TextStyle(fontSize: 13, color: Colors.grey)),
                      subtitle: Text(
                        DateFormat('dd/MM/yy').format(_deliveryDate),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      trailing: ElevatedButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _deliveryDate,
                            firstDate: DateTime.now().subtract(const Duration(days: 30)),
                            lastDate: DateTime.now().add(const Duration(days: 365)),
                          );
                          if (picked != null) {
                            setState(() => _deliveryDate = picked);
                          }
                        },
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F172A)),
                        child: const Text('Badlein', style: TextStyle(color: Colors.white)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _orderNotesCtrl,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: 'Order Ke Liye Special Notes / Hidayat (Optional)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('WhatsApp Confirmation Bhejein', style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: const Text('Order bante hi grahak ko WhatsApp bill message jayega'),
                      value: _sendWhatsapp,
                      activeColor: Colors.green,
                      onChanged: (val) => setState(() => _sendWhatsapp = val),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            // ─── 5. SUBMIT ORDER BUTTON ────────────────────────────────────
            ElevatedButton(
              onPressed: _isSubmitting ? null : _submitOrder,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 3,
              ),
              child: _isSubmitting
                  ? const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)),
                        SizedBox(width: 12),
                        Text('Order Save Ho Raha Hai...', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      ],
                    )
                  : Text(
                      _isEditMode ? 'Order Update Karein' : 'Order Darj Karein (${_items.length} Kapde • Rs. ${_totalAmount.toStringAsFixed(0)})',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
      ),
    ),
  ),
);
}
}
