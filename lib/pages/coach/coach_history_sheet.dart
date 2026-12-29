import 'package:flutter/material.dart';
import 'package:toefl/core/ai/ai_engine_client.dart';
import 'package:toefl/core/local/study_repository.dart';
import 'package:toefl/models/coach/coach_conversation.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

/// Conversation history modal sheet: search, group by date (Aujourd'hui / Hier / Plus ancien),
/// resume, create new, rename, pin/unpin, and delete.
Future<CoachConversation?> showCoachHistorySheet(
  BuildContext context, {
  required String activeConversationId,
}) {
  return showModalBottomSheet<CoachConversation>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => _CoachHistorySheet(
      activeConversationId: activeConversationId,
    ),
  );
}

class _CoachHistorySheet extends StatefulWidget {
  const _CoachHistorySheet({required this.activeConversationId});

  final String activeConversationId;

  @override
  State<_CoachHistorySheet> createState() => _CoachHistorySheetState();
}

class _CoachHistorySheetState extends State<_CoachHistorySheet> {
  final _repo = StudyRepository.instance;
  final _searchController = TextEditingController();
  List<CoachConversation> _conversations = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await _repo.getCoachConversations(
      search: _searchController.text,
    );
    if (!mounted) return;
    setState(() {
      _conversations = list;
      _loading = false;
    });
  }

  Future<void> _createNew() async {
    final conv = await _repo.createCoachConversation();
    if (!mounted) return;
    Navigator.pop(context, conv);
  }

  Future<void> _clearAllHistory() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tout effacer ?'),
        content: const Text(
          'Toutes vos conversations Coach, notes de mémoire, votes et brouillons seront supprimés définitivement (et purgés du serveur IA si configuré).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Tout effacer'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await _repo.clearAllCoachData();
    // Best-effort remote erasure on Render AI Engine
    try {
      await AiEngineClient.instance.deleteRemoteLearnerData();
    } catch (_) {}
    final fresh = await _repo.ensureDefaultConversation();
    if (!mounted) return;
    Navigator.pop(context, fresh);
  }

  Future<void> _rename(CoachConversation conv) async {
    final ctrl = TextEditingController(text: conv.title);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Renommer la conversation'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Ex: Present Perfect Grammar'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newTitle != null && newTitle.isNotEmpty) {
      await _repo.renameCoachConversation(conv.id, newTitle);
      await _load();
    }
  }

  String _dateGroup(CoachConversation c) {
    if (c.isPinned) return 'ÉPINGLÉES';
    final dt = DateTime.tryParse(c.updatedAt);
    if (dt == null) return 'PLUS ANCIEN';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'AUJOURD\'HUI';
    if (diff == 1) return 'HIER';
    return 'PLUS ANCIEN';
  }

  String _timeShort(String iso) {
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '';
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final groups = <String, List<CoachConversation>>{};
    for (final c in _conversations) {
      groups.putIfAbsent(_dateGroup(c), () => []).add(c);
    }
    const order = ['ÉPINGLÉES', 'AUJOURD\'HUI', 'HIER', 'PLUS ANCIEN'];

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      expand: false,
      builder: (_, scrollController) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            12,
            18,
            MediaQuery.of(context).viewInsets.bottom + 16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: HexColor(neutral40),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Historique des conversations',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: HexColor(neutral90),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tout effacer (historique & mémoire)',
                    onPressed: _conversations.isEmpty ? null : _clearAllHistory,
                    icon: Icon(
                      Icons.delete_sweep_outlined,
                      color: _conversations.isEmpty
                          ? HexColor(neutral50)
                          : Colors.red.shade700,
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _createNew,
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('Nouvelle',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _searchController,
                onChanged: (_) => _load(),
                decoration: InputDecoration(
                  hintText: 'Rechercher une discussion…',
                  prefixIcon: Icon(Icons.search_rounded,
                      size: 19, color: HexColor(neutral60)),
                  filled: true,
                  fillColor: HexColor(neutral20),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: _loading
                    ? const MyToeflLoader(label: 'Chargement de l\'historique…')
                    : _conversations.isEmpty
                        ? Center(
                            child: Text(
                              'Aucune conversation trouvée.',
                              style: TextStyle(color: HexColor(neutral60)),
                            ),
                          )
                        : ListView(
                            controller: scrollController,
                            children: [
                              for (final grp in order)
                                if ((groups[grp] ?? const []).isNotEmpty) ...[
                                  Padding(
                                    padding:
                                        const EdgeInsets.fromLTRB(4, 10, 4, 6),
                                    child: Text(
                                      grp,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.6,
                                        color: HexColor(neutral60),
                                      ),
                                    ),
                                  ),
                                  ...groups[grp]!.map((c) {
                                    final active =
                                        c.id == widget.activeConversationId;
                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      decoration: BoxDecoration(
                                        color: active
                                            ? HexColor(mariner50)
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(13),
                                        border: Border.all(
                                          color: active
                                              ? primary
                                              : HexColor(neutral40),
                                        ),
                                      ),
                                      child: ListTile(
                                        dense: true,
                                        onTap: () => Navigator.pop(context, c),
                                        leading: Icon(
                                          c.isPinned
                                              ? Icons.push_pin_rounded
                                              : Icons.chat_bubble_outline_rounded,
                                          size: 19,
                                          color: active
                                              ? primary
                                              : HexColor(neutral60),
                                        ),
                                        title: Text(
                                          c.title,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: HexColor(neutral90),
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        subtitle: Text(
                                          c.subtitle.isNotEmpty
                                              ? c.subtitle
                                              : 'Session MYTOEFL Coach',
                                          style: TextStyle(
                                              fontSize: 11.5,
                                              color: HexColor(neutral60)),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              _timeShort(c.updatedAt),
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                color: HexColor(neutral50),
                                              ),
                                            ),
                                            PopupMenuButton<String>(
                                              icon: Icon(Icons.more_vert_rounded,
                                                  size: 18,
                                                  color: HexColor(neutral60)),
                                              onSelected: (action) async {
                                                if (action == 'rename') {
                                                  await _rename(c);
                                                } else if (action == 'pin') {
                                                  await _repo
                                                      .togglePinCoachConversation(
                                                          c.id, !c.isPinned);
                                                  await _load();
                                                } else if (action == 'delete') {
                                                  await _repo
                                                      .deleteCoachConversation(
                                                          c.id);
                                                  await _load();
                                                }
                                              },
                                              itemBuilder: (_) => [
                                                const PopupMenuItem(
                                                  value: 'rename',
                                                  child: Text('Renommer'),
                                                ),
                                                PopupMenuItem(
                                                  value: 'pin',
                                                  child: Text(c.isPinned
                                                      ? 'Désépingler'
                                                      : 'Épingler'),
                                                ),
                                                const PopupMenuItem(
                                                  value: 'delete',
                                                  child: Text(
                                                    'Supprimer',
                                                    style: TextStyle(
                                                        color: Colors.red),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }),
                                ],
                            ],
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
