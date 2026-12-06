import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:excel/excel.dart' as xl;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart' as intl;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TiPetraApp());
}

class TiPetraApp extends StatelessWidget {
  const TiPetraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'تي بترا',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0F172A),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFF59E0B),
          secondary: Color(0xFF38BDF8),
          surface: Color(0xFF1E293B),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1E293B),
          centerTitle: true,
        ),
      ),
      home: const Directionality(
        textDirection: ui.TextDirection.rtl,
        child: MainHomeScreen(),
      ),
    );
  }
}

class DBHelper {
  static Database? _db;

  static Future<Database> get db async {
    if (_db != null) return _db!;
    final path = p.join(await getDatabasesPath(), 'ti_petra.db');
    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE members (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            member_code TEXT UNIQUE NOT NULL,
            full_name TEXT NOT NULL,
            family_name TEXT NOT NULL,
            phone TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE attendance (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            member_code TEXT NOT NULL,
            scan_date TEXT NOT NULL,
            scan_time TEXT NOT NULL,
            UNIQUE(member_code, scan_date)
          )
        ''');
      },
    );
    return _db!;
  }
}

class MainHomeScreen extends StatefulWidget {
  const MainHomeScreen({super.key});

  @override
  State<MainHomeScreen> createState() => _MainHomeScreenState();
}

class _MainHomeScreenState extends State<MainHomeScreen> {
  int _currentIndex = 0;

  final List<Widget> _pages = const [
    ScanScreen(),
    MembersScreen(),
    ReportsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'تي بترا - حضور المخدومين',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
        ),
      ),
      body: _pages[_currentIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        backgroundColor: const Color(0xFF1E293B),
        onDestinationSelected: (i) => setState(() => _currentIndex = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.qr_code_scanner),
            label: 'تسجيل الحضور',
          ),
          NavigationDestination(
            icon: Icon(Icons.badge),
            label: 'المخدومين والميداليات',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart),
            label: 'التقارير',
          ),
        ],
      ),
    );
  }
}

// ---------------- 1. شاشة مسح الكاميرا ----------------
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  String _statusMessage = 'وجّه الكاميرا نحو QR الميدالية';
  Color _statusColor = const Color(0xFF38BDF8);
  int _todayCount = 0;
  String? _lastScannedCode;
  DateTime? _lastScanTime;

  @override
  void initState() {
    super.initState();
    _loadTodayCount();
  }

  Future<void> _loadTodayCount() async {
    final database = await DBHelper.db;
    final today = intl.DateFormat('yyyy-MM-dd').format(DateTime.now());
    final res = await database.rawQuery(
      'SELECT COUNT(*) as c FROM attendance WHERE scan_date = ?',
      [today],
    );
    if (mounted) {
      setState(() => _todayCount = (res.first['c'] as int?) ?? 0);
    }
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    final code = capture.barcodes.firstOrNull?.rawValue?.trim();
    if (code == null || code.isEmpty) return;

    final now = DateTime.now();
    if (_lastScannedCode == code &&
        _lastScanTime != null &&
        now.difference(_lastScanTime!).inSeconds < 3) {
      return;
    }
    _lastScannedCode = code;
    _lastScanTime = now;

    final database = await DBHelper.db;
    final members = await database.query(
      'members',
      where: 'member_code = ?',
      whereArgs: [code],
    );

    if (members.isEmpty) {
      setState(() {
        _statusMessage = '❌ كود غير مسجل: $code';
        _statusColor = Colors.redAccent;
      });
      return;
    }

    final name = members.first['full_name'] as String;
    final family = members.first['family_name'] as String;
    final today = intl.DateFormat('yyyy-MM-dd').format(now);
    final timeStr = intl.DateFormat('HH:mm:ss').format(now);

    try {
      await database.insert('attendance', {
        'member_code': code,
        'scan_date': today,
        'scan_time': timeStr,
      });
      setState(() {
        _statusMessage = '✅ تم تسجيل: $name\nالأسرة: $family | $timeStr';
        _statusColor = Colors.greenAccent;
      });
      _loadTodayCount();
    } catch (_) {
      setState(() {
        _statusMessage = '⚠️ مسجل بالفعل اليوم: $name ($family)';
        _statusColor = Colors.amber;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          flex: 3,
          child: Container(
            margin: const EdgeInsets.all(16),
            clipBehavior: Clip.hardEdge,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFF59E0B), width: 3),
            ),
            child: MobileScanner(onDetect: _onDetect),
          ),
        ),
        Expanded(
          flex: 2,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _statusMessage,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: _statusColor,
                  ),
                ),
                const SizedBox(height: 16),
                Chip(
                  label: Text(
                    'إجمالي حضور اليوم: $_todayCount',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------- 2. شاشة المخدومين والميداليات ----------------
class MembersScreen extends StatefulWidget {
  const MembersScreen({super.key});

  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  final _codeCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _familyCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  List> _members = [];

  @override
  void initState() {
    super.initState();
    _loadMembers();
  }

  Future<void> _loadMembers() async {
    final database = await DBHelper.db;
    final data = await database.query('members', orderBy: 'id DESC');
    if (mounted) setState(() => _members = data);
  }

  Future<void> _addMember() async {
    final code = _codeCtrl.text.trim();
    final name = _nameCtrl.text.trim();
    final family = _familyCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();

    if (code.isEmpty || name.isEmpty || family.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل الكود واسم المخدوم واسم الأسرة')),
      );
      return;
    }

    final database = await DBHelper.db;
    try {
      await database.insert('members', {
        'member_code': code,
        'full_name': name,
        'family_name': family,
        'phone': phone,
      });
      _codeCtrl.clear();
      _nameCtrl.clear();
      _loadMembers();
      if (mounted) _showMedalDialog(code, name, family);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('هذا الكود مسجل لمخدوم آخر بالفعل!')),
        );
      }
    }
  }

  void _showMedalDialog(String code, String name, String family) {
    final medalKey = GlobalKey();
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: ui.TextDirection.rtl,
        child: AlertDialog(
          title: const Text('ميدالية المخدوم (وجه + ظهر QR)'),
          content: RepaintBoundary(
            key: medalKey,
            child: Container(
              color: const Color(0xFF0F172A),
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 260,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      border: Border.all(color: const Color(0xFFF59E0B), width: 2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        Text('أسرة: $family',
                            style: const TextStyle(
                                color: Color(0xFFF59E0B),
                                fontSize: 16,
                                fontWeight: FontWeight.bold)),
                        const Divider(),
                        Text(name,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        Text('ID: $code',
                            style: const TextStyle(color: Colors.grey)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: 260,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        QrImageView(data: code, size: 150),
                        Text(code,
                            style: const TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.share),
              label: const Text('مشاركة للطباعة'),
              onPressed: () async {
                final boundary = medalKey.currentContext!.findRenderObject()
                    as RenderRepaintBoundary;
                final img = await boundary.toImage(pixelRatio: 3.0);
                final byteData =
                    await img.toByteData(format: ui.ImageByteFormat.png);
                final dir = await getTemporaryDirectory();
                final file = File('${dir.path}/medal_$code.png');
                await file.writeAsBytes(byteData!.buffer.asUint8List());
                await Share.shareXFiles([XFile(file.path)],
                    text: 'ميدالية $name - أسرة $family');
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _codeCtrl,
          decoration: const InputDecoration(
              labelText: 'كود المخدوم (مثال: 1001)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _nameCtrl,
          decoration: const InputDecoration(
              labelText: 'اسم المخدوم ثلاثي', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _familyCtrl,
          decoration: const InputDecoration(
              labelText: 'اسم الأسرة', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _phoneCtrl,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
              labelText: 'رقم الموبايل (اختياري)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 14),
        ElevatedButton.icon(
          icon: const Icon(Icons.save),
          label: const Text('حفظ وتوليد الميدالية'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.green,
            foregroundColor: Colors.white,
            minimumSize: const Size(double.infinity, 48),
          ),
          onPressed: _addMember,
        ),
        const Divider(height: 30),
        const Text('المخدومين المسجلين (اضغط لعرض الميدالية):',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 8),
        ..._members.map((m) => Card(
              child: ListTile(
                leading: CircleAvatar(child: Text(m['member_code'])),
                title: Text(m['full_name']),
                subtitle: Text('أسرة: ${m['family_name']}'),
                trailing: const Icon(Icons.qr_code),
                onTap: () => _showMedalDialog(
                    m['member_code'], m['full_name'], m['family_name']),
              ),
            )),
      ],
    );
  }
}

// ---------------- 3. شاشة التقارير وتصدير Excel ----------------
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String _reportType = 'يومي';
  final _filterCtrl = TextEditingController(
      text: intl.DateFormat('yyyy-MM-dd').format(DateTime.now()));
  List<List<String>> _rows = [];

  @override
  void initState() {
    super.initState();
    _loadReport();
  }

  Future<void> _loadReport() async {
    final database = await DBHelper.db;
    final val = _filterCtrl.text.trim();
    final List<List<String>> result = [];

    if (_reportType == 'يومي') {
      final data = await database.rawQuery('''
        SELECT m.member_code, m.full_name, m.family_name, a.scan_time
        FROM attendance a JOIN members m ON a.member_code = m.member_code
        WHERE a.scan_date = ? ORDER BY a.scan_time
      ''', [val]);
      result.add(['الكود', 'الاسم', 'الأسرة', 'الوقت']);
      for (final r in data) {
        result.add([
          r['member_code'].toString(),
          r['full_name'].toString(),
          r['family_name'].toString(),
          r['scan_time'].toString(),
        ]);
      }
    } else {
      final prefix = _reportType == 'شهري'
          ? (val.length >= 7 ? val.substring(0, 7) : val)
          : (val.length >= 4 ? val.substring(0, 4) : val);
      final data = await database.rawQuery('''
        SELECT m.member_code, m.full_name, m.family_name, COUNT(a.id) as total
        FROM members m LEFT JOIN attendance a
        ON m.member_code = a.member_code AND a.scan_date LIKE ?
        GROUP BY m.member_code ORDER BY total DESC
      ''', ['$prefix%']);
      result.add(['الكود', 'الاسم', 'الأسرة', 'أيام الحضور']);
      for (final r in data) {
        result.add([
          r['member_code'].toString(),
          r['full_name'].toString(),
          r['family_name'].toString(),
          r['total'].toString(),
        ]);
      }
    }
    if (mounted) setState(() => _rows = result);
  }

  Future<void> _exportExcel() async {
    if (_rows.length <= 1) return;
    final excel = xl.Excel.createExcel();
    final sheet = excel['تقرير_الحضور'];
    excel.setDefaultSheet('تقرير_الحضور');
    for (final row in _rows) {
      sheet.appendRow(row.map((e) => xl.TextCellValue(e)).toList());
    }
    final bytes = excel.encode();
    if (bytes == null) return;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/ti_petra_report.xlsx');
    await file.writeAsBytes(bytes);
    await Share.shareXFiles([XFile(file.path)], text: 'تقرير حضور تي بترا');
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'يومي', label: Text('يومي')),
              ButtonSegment(value: 'شهري', label: Text('شهري')),
              ButtonSegment(value: 'سنوي', label: Text('سنوي')),
            ],
            selected: {_reportType},
            onSelectionChanged: (s) {
              setState(() => _reportType = s.first);
              _loadReport();
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _filterCtrl,
                  decoration: const InputDecoration(
                    labelText: 'التاريخ (YYYY-MM-DD أو YYYY-MM أو YYYY)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                icon: const Icon(Icons.search),
                onPressed: _loadReport,
              ),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                icon: const Icon(Icons.share),
                tooltip: 'تصدير Excel',
                onPressed: _exportExcel,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView.builder(
              itemCount: _rows.length > 1 ? _rows.length - 1 : 0,
              itemBuilder: (ctx, i) {
                final r = _rows[i + 1];
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(child: Text(r[0])),
                    title: Text(r[1]),
                    subtitle: Text('أسرة: ${r[2]}'),
                    trailing: Text(r[3],
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFF59E0B))),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}