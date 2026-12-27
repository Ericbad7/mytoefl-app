import 'package:flutter/material.dart';
import 'package:toefl/core/resources/resource_models.dart';
import 'package:toefl/core/resources/resource_repository.dart';
import 'package:toefl/core/resources/resource_sync_service.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

/// Opens the Resource Intelligence management & sync modal (used in SoloProfile & EnrichedResources).
Future<bool?> showResourceSyncSheet(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => const _ResourceSyncSheet(),
  );
}

class _ResourceSyncSheet extends StatefulWidget {
  const _ResourceSyncSheet();

  @override
  State<_ResourceSyncSheet> createState() => _ResourceSyncSheetState();
}

class _ResourceSyncSheetState extends State<_ResourceSyncSheet> {
  final _repo = ResourceRepository.instance;
  final _sync = ResourceSyncService.instance;
  final _manifestController = TextEditingController();
  final _onDemandController = TextEditingController();

  ResourceStats? _stats;
  List<ResourceSource> _sources = [];
  List<ResourceSyncLog> _logs = [];
  bool _loading = true;
  bool _syncing = false;
  String? _statusMsg;
  bool _statusError = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _manifestController.dispose();
    _onDemandController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final stats = await _repo.getStats();
    final sources = await _repo.getSources();
    final logs = await _repo.getSyncLogs(limit: 6);
    final manifestUrl = await _sync.getManifestUrl();
    final onDemandUrl = await _sync.getOnDemandApiUrl();

    if (!mounted) return;
    _manifestController.text = manifestUrl;
    _onDemandController.text = onDemandUrl;
    setState(() {
      _stats = stats;
      _sources = sources;
      _logs = logs;
      _loading = false;
    });
  }

  Future<void> _saveUrlsAndSync({required bool runSync}) async {
    await _sync.setManifestUrl(_manifestController.text);
    await _sync.setOnDemandApiUrl(_onDemandController.text);

    if (!runSync) {
      if (!mounted) return;
      setState(() {
        _statusError = false;
        _statusMsg = 'Configuration enregistrée localement.';
      });
      return;
    }

    setState(() {
      _syncing = true;
      _statusError = false;
      _statusMsg = 'Téléchargement et indexation hors-ligne...';
    });

    final res = await _sync.syncFromConfiguredManifest();
    await _load();
    if (!mounted) return;
    setState(() {
      _syncing = false;
      _statusError = !res.ok;
      _statusMsg = res.message;
      if (res.ok) _changed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (_, scrollController) => SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                controller: scrollController,
                padding: EdgeInsets.fromLTRB(
                  20,
                  14,
                  20,
                  MediaQuery.of(context).viewInsets.bottom + 24,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: HexColor(neutral40),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Icon(Icons.hub_rounded, color: primary, size: 22),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Base documentaire & Synchro',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: HexColor(neutral90),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(context, _changed),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Stats row
                    if (_stats != null) ...[
                      Row(
                        children: [
                          _miniStat('Docs', '${_stats!.totalDocuments}', primary),
                          const SizedBox(width: 8),
                          _miniStat('Index RAG', '${_stats!.totalChunks}',
                              HexColor('#6A5AE0')),
                          const SizedBox(width: 8),
                          _miniStat('Sources',
                              '${_stats!.enabledSources}/${_stats!.totalSources}',
                              const Color(0xFF2E7D32)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Moteur local : ${_stats!.ftsMode.toUpperCase()} • Pack : ${_stats!.latestBundleVersion.isEmpty ? "seed" : _stats!.latestBundleVersion} • Citations Coach : ${_stats!.usageCount}',
                        style:
                            TextStyle(fontSize: 11.5, color: HexColor(neutral60)),
                      ),
                    ],
                    const SizedBox(height: 18),

                    // Option A: Centralized Manifest URL
                    Text(
                      'Option A — URL du manifeste / bundle JSON',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: HexColor(neutral90),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Ex. GitHub Pages / Releases généré par tools/resource_scraper.',
                      style:
                          TextStyle(fontSize: 11.5, color: HexColor(neutral60)),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _manifestController,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      decoration: InputDecoration(
                        hintText: 'https://.../manifest.json',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Option B: Optional On-Demand API URL
                    Text(
                      'Option B — API FastAPI ponctuelle (optionnel)',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: HexColor(neutral90),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Utilisée uniquement si le Coach ne trouve rien dans SQLite local.',
                      style:
                          TextStyle(fontSize: 11.5, color: HexColor(neutral60)),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _onDemandController,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      decoration: InputDecoration(
                        hintText: 'http://192.168.1.x:8000',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                    ),
                    if (_statusMsg != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: _statusError
                              ? const Color(0xFFFFEBEE)
                              : HexColor(mariner50),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _statusMsg!,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: _statusError
                                ? Colors.red.shade900
                                : HexColor(mariner900),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _syncing
                                ? null
                                : () => _saveUrlsAndSync(runSync: false),
                            child: const Text('Enregistrer URLs'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: primary,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: _syncing
                                ? null
                                : () => _saveUrlsAndSync(runSync: true),
                            icon: _syncing
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.sync_rounded, size: 18),
                            label: const Text('Synchroniser'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Sources list
                    Text(
                      'Sources actives (${_sources.length})',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: HexColor(neutral90),
                      ),
                    ),
                    const SizedBox(height: 6),
                    ..._sources.map((src) => SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          activeThumbColor: primary,
                          title: Text(
                            src.name,
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${ResourceCategory.labelFr(src.category)} • ${src.licenseMode}',
                            style: TextStyle(
                                fontSize: 11.5, color: HexColor(neutral60)),
                          ),
                          value: src.isEnabled,
                          onChanged: (val) async {
                            await _repo.toggleSourceEnabled(src.id, val);
                            _changed = true;
                            await _load();
                          },
                        )),

                    if (_logs.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Historique des collectes',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: HexColor(neutral90),
                        ),
                      ),
                      const SizedBox(height: 6),
                      ..._logs.map((l) => Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: HexColor(neutral20),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  l.status == 'success'
                                      ? Icons.check_circle_rounded
                                      : Icons.error_outline_rounded,
                                  size: 18,
                                  color: l.status == 'success'
                                      ? HexColor(colorSuccess)
                                      : Colors.red,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    l.status == 'success'
                                        ? '${l.syncType} (${l.bundleVersion}) : +${l.docsAdded} / ~${l.docsUpdated}'
                                        : '${l.syncType} échoué : ${l.errorMessage}',
                                    style: const TextStyle(fontSize: 12),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          )),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  Widget _miniStat(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
            Text(
              label,
              style: TextStyle(fontSize: 11, color: HexColor(neutral60)),
            ),
          ],
        ),
      ),
    );
  }
}
