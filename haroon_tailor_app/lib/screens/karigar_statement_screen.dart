import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../services/api_service.dart';
import '../services/karigar_service.dart';
import '../widgets/karigar_entry_dialogs.dart';

class KarigarStatementScreen extends StatefulWidget {
  final Map<String, dynamic> worker;

  const KarigarStatementScreen({super.key, required this.worker});

  @override
  State<KarigarStatementScreen> createState() => _KarigarStatementScreenState();
}

class _KarigarStatementScreenState extends State<KarigarStatementScreen> {
  late DateTime _selectedMonth;
  KarigarMonthlyStatement? _statement;
  bool _isLoading = true;
  Map<String, dynamic> _shopSettings = {};
  final ScrollController _listScrollCtrl = ScrollController();

  int get _workerId => (widget.worker['id'] as num?)?.toInt() ?? 0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth = DateTime(now.year, now.month, 1);
    _loadData();
  }

  @override
  void dispose() {
    _listScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final stmt = await KarigarService.computeMonthlyStatement(
        workerId: _workerId,
        year: _selectedMonth.year,
        month: _selectedMonth.month,
      );
      final shop = await ApiService.getShopSettings();
      if (mounted) {
        setState(() {
          _statement = stmt;
          _shopSettings = shop;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _changeMonth(int delta) {
    setState(() {
      _selectedMonth = DateTime(_selectedMonth.year, _selectedMonth.month + delta, 1);
    });
    _loadData();
  }

  String _formatDateShort(String raw) {
    final dt = DateTime.tryParse(raw);
    if (dt != null) return DateFormat('dd/MM/yy').format(dt);
    return raw;
  }

  String _formatBalanceLabel(double net, {bool isClosing = false}) {
    if (net.abs() < 0.01) {
      return 'Hisab Clear (Rs. 0)';
    }
    if (net > 0) {
      return '${isClosing ? "Worker Ko Dena Baaki" : "Pichhla Dena Baaki"}: Rs. ${net.toStringAsFixed(0)}';
    }
    return '${isClosing ? "Advance Bacha Hua (Worker Par)" : "Pichhla Advance Bacha Hua"}: Rs. ${net.abs().toStringAsFixed(0)}';
  }

  Future<Uint8List> _buildStatementPdf() async {
    final doc = pw.Document();
    final stmt = _statement!;
    final workerName = (widget.worker['name'] ?? 'Worker').toString();
    final workerRole = (widget.worker['role'] ?? 'Stitching').toString();
    final workerMobile = (widget.worker['mobile'] ?? '').toString().trim();
    final defaultGarment = (widget.worker['default_garment'] ?? '').toString().trim();
    final monthTitle = DateFormat('MMMM yyyy').format(_selectedMonth);
    final shopName = (_shopSettings['shop_name'] ?? 'HAROON TAILOR').toString().toUpperCase();
    final shopPhone = (_shopSettings['phone'] ?? '').toString().trim();
    final shopAddress = (_shopSettings['address'] ?? '').toString().trim();

    String pdfBalShort(double val) {
      if (val.abs() < 0.01) return 'Rs. 0';
      return val > 0
          ? 'Due: Rs. ${val.toStringAsFixed(0)}'
          : 'Adv: Rs. ${val.abs().toStringAsFixed(0)}';
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          // 1. Shop Header
          pw.Container(
            padding: const pw.EdgeInsets.only(bottom: 10),
            decoration: const pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(width: 1.5, color: PdfColors.grey800)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(shopName, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
                    if (shopAddress.isNotEmpty)
                      pw.Text(shopAddress, style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                    if (shopPhone.isNotEmpty)
                      pw.Text('Ph: $shopPhone', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('KARIGAR MONTHLY STATEMENT', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                    pw.SizedBox(height: 2),
                    pw.Text('Month: $monthTitle', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey800)),
                    pw.Text('Printed: ${DateFormat('dd/MM/yy').format(DateTime.now())}', style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 12),

          // 2. Worker Info Card
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey100,
              border: pw.Border.all(color: PdfColors.grey400, width: 0.8),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Worker Name: $workerName', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                    if (workerMobile.isNotEmpty)
                      pw.Text('Mobile: $workerMobile', style: const pw.TextStyle(fontSize: 9.5)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('Work Category: $workerRole', style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
                    if (defaultGarment.isNotEmpty)
                      pw.Text('Primary Garment: $defaultGarment', style: const pw.TextStyle(fontSize: 9.5)),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 12),

          // 3. Clear 4-Box Financial Summary
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey700, width: 1),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('MONTHLY SUMMARY ($monthTitle)', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.grey800)),
                pw.SizedBox(height: 8),
                pw.Row(
                  children: [
                    pw.Expanded(
                      child: pw.Container(
                        padding: const pw.EdgeInsets.all(6),
                        decoration: const pw.BoxDecoration(color: PdfColors.grey100),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text('Opening Carry Forward', style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
                            pw.SizedBox(height: 2),
                            pw.Text(
                              stmt.openingNet > 0
                                  ? 'Dena Baaki: Rs. ${stmt.openingNet.toStringAsFixed(0)}'
                                  : (stmt.openingNet < 0
                                      ? 'Adv Baki: Rs. ${stmt.openingNet.abs().toStringAsFixed(0)}'
                                      : 'Rs. 0'),
                              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ),
                    pw.SizedBox(width: 6),
                    pw.Expanded(
                      child: pw.Container(
                        padding: const pw.EdgeInsets.all(6),
                        decoration: const pw.BoxDecoration(color: PdfColors.grey100),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text('Total Earned (Kamai)', style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
                            pw.SizedBox(height: 2),
                            pw.Text(
                              'Rs. ${stmt.monthEarned.toStringAsFixed(0)} (${stmt.monthPieces} pcs)',
                              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ),
                    pw.SizedBox(width: 6),
                    pw.Expanded(
                      child: pw.Container(
                        padding: const pw.EdgeInsets.all(6),
                        decoration: const pw.BoxDecoration(color: PdfColors.grey100),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text('Advance / Paid', style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
                            pw.SizedBox(height: 2),
                            pw.Text(
                              'Rs. ${stmt.monthAdvance.toStringAsFixed(0)}',
                              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ),
                    pw.SizedBox(width: 6),
                    pw.Expanded(
                      child: pw.Container(
                        padding: const pw.EdgeInsets.all(6),
                        decoration: pw.BoxDecoration(
                          color: PdfColors.blueGrey50,
                          border: pw.Border.all(color: PdfColors.blueGrey700, width: 0.8),
                        ),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              stmt.closingNet >= 0 ? 'Net Dena Baaki' : 'Advance Bacha Hua',
                              style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                            ),
                            pw.SizedBox(height: 2),
                            pw.Text(
                              'Rs. ${stmt.closingNet.abs().toStringAsFixed(0)}',
                              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),

          // 4. Date-Wise History Table
          pw.Text('DATE-WISE WORK & ADVANCE HISTORY', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.6),
            columnWidths: {
              0: const pw.FlexColumnWidth(1.3),
              1: const pw.FlexColumnWidth(3.0),
              2: const pw.FlexColumnWidth(0.8),
              3: const pw.FlexColumnWidth(1.0),
              4: const pw.FlexColumnWidth(1.3),
              5: const pw.FlexColumnWidth(1.3),
              6: const pw.FlexColumnWidth(1.6),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey300),
                children: [
                  _pdfCell('Date', bold: true),
                  _pdfCell('Work / Garment / Note', bold: true),
                  _pdfCell('Qty', bold: true, align: pw.TextAlign.center),
                  _pdfCell('Rate', bold: true, align: pw.TextAlign.right),
                  _pdfCell('Earned', bold: true, align: pw.TextAlign.right),
                  _pdfCell('Advance', bold: true, align: pw.TextAlign.right),
                  _pdfCell('Balance', bold: true, align: pw.TextAlign.right),
                ],
              ),
              if (stmt.openingNet.abs() >= 0.01)
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey100),
                  children: [
                    _pdfCell('Opening'),
                    _pdfCell(stmt.openingNet > 0 ? 'Pichhle Mahine Ka Dena Baaki' : 'Pichhla Advance Carry Forward'),
                    _pdfCell('-', align: pw.TextAlign.center),
                    _pdfCell('-', align: pw.TextAlign.right),
                    _pdfCell('-', align: pw.TextAlign.right),
                    _pdfCell('-', align: pw.TextAlign.right),
                    _pdfCell(pdfBalShort(stmt.openingNet), bold: true, align: pw.TextAlign.right),
                  ],
                ),
              if (stmt.entries.isEmpty)
                pw.TableRow(
                  children: [
                    _pdfCell('-'),
                    _pdfCell('Is mahine me koi entry nahi hai.'),
                    _pdfCell('-', align: pw.TextAlign.center),
                    _pdfCell('-', align: pw.TextAlign.right),
                    _pdfCell('0', align: pw.TextAlign.right),
                    _pdfCell('0', align: pw.TextAlign.right),
                    _pdfCell(pdfBalShort(stmt.closingNet), align: pw.TextAlign.right),
                  ],
                ),
              ...stmt.entries.map((e) {
                final qty = (e['quantity'] as num?)?.toInt() ?? 0;
                final rate = (e['rate'] as num?)?.toDouble() ?? 0.0;
                final earned = (e['earned'] as num?)?.toDouble() ?? 0.0;
                final adv = (e['advance'] as num?)?.toDouble() ?? 0.0;
                final runBal = (e['running_balance'] as num?)?.toDouble() ?? 0.0;
                final workType = (e['work_type'] ?? '').toString();
                final garment = (e['garment'] ?? '').toString();
                final att = (e['attendance'] ?? '').toString().trim();
                final extra = (e['extra_charges'] as num?)?.toDouble() ?? 0.0;
                final extraReason = (e['extra_charges_reason'] ?? '').toString().trim();
                final note = (e['note'] ?? '').toString().trim();

                final detailParts = <String>[];
                if (workType == 'Daily') {
                  detailParts.add('Daily: ${att.isNotEmpty ? att : "Attendance"}');
                } else if (qty > 0) {
                  detailParts.add('$workType: $garment');
                } else if (extra > 0) {
                  detailParts.add('Extra Charges');
                } else {
                  detailParts.add('Advance / Payment');
                }
                if (extra > 0) {
                  detailParts.add('+Extra Rs.${extra.toStringAsFixed(0)}${extraReason.isNotEmpty ? " ($extraReason)" : ""}');
                }
                if (note.isNotEmpty) {
                  detailParts.add('[$note]');
                }

                return pw.TableRow(
                  children: [
                    _pdfCell(_formatDateShort((e['date'] ?? '').toString())),
                    _pdfCell(detailParts.join(' ')),
                    _pdfCell(workType == 'Daily' ? (att == 'Full Day' ? '1d' : (att == 'Half Day' ? '0.5d' : '0d')) : (qty > 0 ? '$qty' : '-'), align: pw.TextAlign.center),
                    _pdfCell(rate > 0 ? rate.toStringAsFixed(0) : '-', align: pw.TextAlign.right),
                    _pdfCell(earned > 0 ? earned.toStringAsFixed(0) : '-', align: pw.TextAlign.right),
                    _pdfCell(adv > 0 ? adv.toStringAsFixed(0) : '-', align: pw.TextAlign.right),
                    _pdfCell(pdfBalShort(runBal), bold: true, align: pw.TextAlign.right),
                  ],
                );
              }),
              // Totals row
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  _pdfCell('TOTAL', bold: true),
                  _pdfCell('$monthTitle Total', bold: true),
                  _pdfCell('${stmt.monthPieces}', bold: true, align: pw.TextAlign.center),
                  _pdfCell('-', bold: true, align: pw.TextAlign.right),
                  _pdfCell('Rs. ${stmt.monthEarned.toStringAsFixed(0)}', bold: true, align: pw.TextAlign.right),
                  _pdfCell('Rs. ${stmt.monthAdvance.toStringAsFixed(0)}', bold: true, align: pw.TextAlign.right),
                  _pdfCell(pdfBalShort(stmt.closingNet), bold: true, align: pw.TextAlign.right),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 18),

          // 5. Final Agreement & Signatures Box (Client + Worker)
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey700, width: 0.9),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  _formatBalanceLabel(stmt.closingNet, isClosing: true),
                  style: pw.TextStyle(fontSize: 11.5, fontWeight: pw.FontWeight.bold),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  'Upar likha gaya saara hisaab (Kamai, Advance aur Baaki rashi) dono paksho ko manzoor hai.',
                  style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800),
                ),
                pw.SizedBox(height: 36),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Container(width: 170, height: 1, color: PdfColors.black),
                        pw.SizedBox(height: 4),
                        pw.Text('Worker Signature ($workerName)', style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                        pw.Text('Date: ____ / ____ / 20____', style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Container(width: 170, height: 1, color: PdfColors.black),
                        pw.SizedBox(height: 4),
                        pw.Text('Client / Owner Signature ($shopName)', style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
                        pw.Text('Date: ____ / ____ / 20____', style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return doc.save();
  }

  pw.Widget _pdfCell(String text, {bool bold = false, pw.TextAlign align = pw.TextAlign.left}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 8.5,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  Future<void> _downloadOrPrintPdf() async {
    if (_statement == null) return;
    try {
      final bytes = await _buildStatementPdf();
      final cleanName = (widget.worker['name'] ?? 'Worker').toString().replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
      final monthTag = DateFormat('MMM_yyyy').format(_selectedMonth);
      await Printing.layoutPdf(
        name: '${cleanName}_Statement_$monthTag.pdf',
        onLayout: (_) async => bytes,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('PDF error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _sharePdf() async {
    if (_statement == null) return;
    try {
      final bytes = await _buildStatementPdf();
      final cleanName = (widget.worker['name'] ?? 'Worker').toString().replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
      final monthTag = DateFormat('MMM_yyyy').format(_selectedMonth);
      await Printing.sharePdf(
        bytes: bytes,
        filename: '${cleanName}_Statement_$monthTag.pdf',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Share error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _deleteEntry(int entryId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Entry Hatayein?'),
        content: const Text('Kya aap ye entry delete karna chahte hain?'),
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
      await KarigarService.deleteEntry(entryId);
      _loadData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final workerName = (widget.worker['name'] ?? 'Worker').toString();
    final workerRole = (widget.worker['role'] ?? 'Stitching').toString();
    final defaultGarment = (widget.worker['default_garment'] ?? '').toString();
    final monthLabel = DateFormat('MMMM yyyy').format(_selectedMonth);
    final stmt = _statement;

    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(workerName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
            Text(
              '$workerRole${defaultGarment.isNotEmpty ? ' • Default: $defaultGarment' : ''}',
              style: const TextStyle(fontSize: 11.5, color: Colors.white70),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.share),
            tooltip: 'Share Statement PDF',
            onPressed: _isLoading ? null : _sharePdf,
          ),
          IconButton(
            icon: const Icon(Icons.picture_as_pdf),
            tooltip: 'Download / Print Statement PDF',
            onPressed: _isLoading ? null : _downloadOrPrintPdf,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF0F172A),
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('+ Kaam / Advance', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        onPressed: () async {
          final saved = await showKarigarEntrySheet(
            context,
            initialWorkerId: _workerId,
            initialDate: DateTime(_selectedMonth.year, _selectedMonth.month, DateTime.now().day.clamp(1, 28)),
          );
          if (saved == true) _loadData();
        },
      ),
      body: _isLoading || stmt == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // 1. Month Picker Bar
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chevron_left),
                        onPressed: () => _changeMonth(-1),
                      ),
                      Text(
                        monthLabel,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF0F172A)),
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_right),
                        onPressed: () => _changeMonth(1),
                      ),
                    ],
                  ),
                ),

                // 2. Summary Card + Carry Forward + Download Bar
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: Colors.grey.shade300),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        children: [
                          // Opening carry forward row
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.grey.shade300),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Pichhla Carry Forward:', style: TextStyle(fontSize: 12.5, color: Color(0xFF475569), fontWeight: FontWeight.w600)),
                                Text(
                                  stmt.openingNet > 0
                                      ? 'Dena Baaki Rs. ${stmt.openingNet.toStringAsFixed(0)}'
                                      : (stmt.openingNet < 0
                                          ? 'Adv Bacha Rs. ${stmt.openingNet.abs().toStringAsFixed(0)}'
                                          : 'Rs. 0'),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: stmt.openingNet < 0 ? Colors.red.shade700 : const Color(0xFF0F172A),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: _summaryTile(
                                  'Kamai (${stmt.monthPieces} pcs)',
                                  'Rs. ${stmt.monthEarned.toStringAsFixed(0)}',
                                  const Color(0xFF0F766E),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _summaryTile(
                                  'Advance Diya',
                                  'Rs. ${stmt.monthAdvance.toStringAsFixed(0)}',
                                  const Color(0xFFD97706),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _summaryTile(
                                  stmt.closingNet >= 0 ? 'Dena Baaki' : 'Adv Bacha Hua',
                                  'Rs. ${stmt.closingNet.abs().toStringAsFixed(0)}',
                                  stmt.closingNet >= 0 ? const Color(0xFF1E40AF) : const Color(0xFFDC2626),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  icon: const Icon(Icons.picture_as_pdf, size: 17, color: Color(0xFF0F172A)),
                                  label: const Text('Download / Print PDF', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
                                  onPressed: _downloadOrPrintPdf,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: ElevatedButton.icon(
                                  icon: const Icon(Icons.share, size: 17, color: Colors.white),
                                  label: const Text('Share PDF', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white)),
                                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
                                  onPressed: _sharePdf,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // 3. Date-Wise History List
                Expanded(
                  child: stmt.entries.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.receipt_long_outlined, size: 48, color: Colors.grey.shade400),
                              const SizedBox(height: 8),
                              Text('$monthLabel me koi entry nahi hai.', style: TextStyle(color: Colors.grey.shade600, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 4),
                              Text('Neeche "+ Kaam / Advance" dabayein.', style: TextStyle(color: Colors.grey.shade500, fontSize: 12)),
                            ],
                          ),
                        )
                      : Scrollbar(
                          controller: _listScrollCtrl,
                          thumbVisibility: true,
                          interactive: true,
                          thickness: 6,
                          radius: const Radius.circular(8),
                          child: ListView.builder(
                            controller: _listScrollCtrl,
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 88),
                          itemCount: stmt.entries.length,
                          itemBuilder: (ctx, idx) {
                            final e = stmt.entries[idx];
                            final eid = (e['id'] as num?)?.toInt() ?? 0;
                            final qty = (e['quantity'] as num?)?.toInt() ?? 0;
                            final rate = (e['rate'] as num?)?.toDouble() ?? 0.0;
                            final earned = (e['earned'] as num?)?.toDouble() ?? 0.0;
                            final adv = (e['advance'] as num?)?.toDouble() ?? 0.0;
                            final runBal = (e['running_balance'] as num?)?.toDouble() ?? 0.0;
                            final workType = (e['work_type'] ?? '').toString();
                            final garment = (e['garment'] ?? '').toString();
                            final att = (e['attendance'] ?? '').toString().trim();
                            final extra = (e['extra_charges'] as num?)?.toDouble() ?? 0.0;
                            final extraReason = (e['extra_charges_reason'] ?? '').toString().trim();
                            final note = (e['note'] ?? '').toString().trim();

                            String headline;
                            if (workType == 'Daily') {
                              headline = 'Daily • $att${rate > 0 ? ' (₹${rate.toStringAsFixed(0)}/day)' : ''}';
                            } else if (qty > 0) {
                              headline = '$workType • $garment ($qty × ₹${rate.toStringAsFixed(0)})';
                            } else if (extra > 0) {
                              headline = 'Extra Charges';
                            } else {
                              headline = 'Advance / Payment';
                            }

                            return Card(
                              elevation: 0,
                              margin: const EdgeInsets.only(bottom: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(color: Colors.grey.shade300),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Row(
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF0F172A),
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  _formatDateShort((e['date'] ?? '').toString()),
                                                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  headline,
                                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              icon: const Icon(Icons.edit, size: 17, color: Color(0xFF2563EB)),
                                              padding: EdgeInsets.zero,
                                              constraints: const BoxConstraints(),
                                              onPressed: () async {
                                                final updated = await showKarigarEntrySheet(
                                                  context,
                                                  existingEntry: e,
                                                );
                                                if (updated == true) _loadData();
                                              },
                                            ),
                                            const SizedBox(width: 10),
                                            IconButton(
                                              icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                                              padding: EdgeInsets.zero,
                                              constraints: const BoxConstraints(),
                                              onPressed: () => _deleteEntry(eid),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                    if (extra > 0) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        'Extra: +₹${extra.toStringAsFixed(0)}${extraReason.isNotEmpty ? ' ($extraReason)' : ''}',
                                        style: const TextStyle(color: Color(0xFF0F766E), fontWeight: FontWeight.w600, fontSize: 12),
                                      ),
                                    ],
                                    if (note.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text('Note: $note', style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
                                    ],
                                    const Divider(height: 12),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          'Kamai: ₹${earned.toStringAsFixed(0)}',
                                          style: const TextStyle(color: Color(0xFF0F766E), fontWeight: FontWeight.bold, fontSize: 12.5),
                                        ),
                                        Text(
                                          'Adv: ₹${adv.toStringAsFixed(0)}',
                                          style: const TextStyle(color: Color(0xFFD97706), fontWeight: FontWeight.bold, fontSize: 12.5),
                                        ),
                                        Text(
                                          runBal >= 0
                                              ? 'Bal: Due ₹${runBal.toStringAsFixed(0)}'
                                              : 'Bal: Adv ₹${runBal.abs().toStringAsFixed(0)}',
                                          style: TextStyle(
                                            color: runBal >= 0 ? const Color(0xFF1E40AF) : const Color(0xFFDC2626),
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _summaryTile(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: color, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 14, color: color, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
