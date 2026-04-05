import 'package:flutter/material.dart';
import 'run_repo.dart';
import 'run_detail_screen.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<RunSummary>> _future;

  @override
  void initState() {
    super.initState();
    _future = RunRepo.listRuns();
  }

  Future<void> _refresh() async {
    setState(() {
      _future = RunRepo.listRuns();
    });
    await _future; // ให้ RefreshIndicator รอจริง
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('History'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => _refresh(),
          )
        ],
      ),
      body: FutureBuilder<List<RunSummary>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(child: Text('Error: ${snap.error}'));
          }

          final runs = snap.data ?? <RunSummary>[];
          if (runs.isEmpty) {
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                children: const [
                  SizedBox(height: 200),
                  Center(child: Text('No runs yet')),
                ],
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView.separated(
              itemCount: runs.length,
              separatorBuilder: (context, index) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final r = runs[i];
                return ListTile(
                  title: Text('${r.distanceKm.toStringAsFixed(2)} km • ${r.paceText} min/km'),
                  subtitle: Text(r.startAt.toString()),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => RunDetailScreen(summary: r)),
                    );
                    await _refresh();
                  },
                );
              },
            ),
          );
        },
      ),
    );
  }
}
