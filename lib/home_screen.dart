import 'package:flutter/material.dart';
import 'run_repo.dart';
import 'run_screen.dart';
import 'run_detail_screen.dart';
import 'screenshot_import_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<List<RunSummary>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = RunRepo.listRuns();
  }

  Future<void> _openAppleHealthPoc() async {
    final result = await Navigator.pushNamed(context, '/poc/apple-health');
    if (result == true) {
      setState(() => _reload());
    }
  }

  Future<void> _openScreenshotImport() async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const ScreenshotImportScreen()),
    );
    if (result == true) {
      setState(() => _reload());
    }
  }

  Future<void> _startRun() async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const RunScreen()),
    );

    if (result == true) {
      setState(() {
        _reload();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const ktbBlue = Color(0xFF0070C0);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FB),
      appBar: AppBar(
        title: const Text('Vayu Run'),
        backgroundColor: ktbBlue,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          // Hero CTA
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Column(
              children: [
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ktbBlue,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: _startRun,
                    icon: const Icon(Icons.directions_run),
                    label: const Text(
                      'START RUN',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ktbBlue,
                      side: const BorderSide(color: ktbBlue, width: 1.2),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: _openAppleHealthPoc,
                    icon: const Icon(Icons.favorite),
                    label: const Text(
                      'Apple Health Import',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ktbBlue,
                      side: const BorderSide(color: ktbBlue, width: 1.2),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: _openScreenshotImport,
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text(
                      'นำเข้าจากภาพหน้าจอ',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // History header
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'History',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ),

          // History list
          Expanded(
            child: FutureBuilder<List<RunSummary>>(
              future: _future,
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final runs = snap.data!;
                if (runs.isEmpty) {
                  return const Center(
                    child: Text('No runs yet. Tap START RUN to begin.'),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async {
                    setState(() => _reload());
                    await _future;
                  },
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    itemCount: runs.length,
                    separatorBuilder: (context, index) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final r = runs[i];
                      return _runCard(r);
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _runCard(RunSummary r) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => RunDetailScreen(summary: r)),
        );
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 16)],
          border: Border.all(color: const Color(0xFFEAF1FB)),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: const Color(0xFFEAF4FF),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.route, color: Color(0xFF0070C0)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${r.distanceKm.toStringAsFixed(2)} km • ${r.paceText} min/km',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    r.startAt.toString(),
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.black54,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: Colors.black45),
          ],
        ),
      ),
    );
  }
}
