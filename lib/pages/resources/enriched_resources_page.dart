import 'package:flutter/material.dart';
import 'package:toefl/core/resources/resource_models.dart';
import 'package:toefl/core/resources/resource_repository.dart';
import 'package:toefl/pages/resources/resource_detail_page.dart';
import 'package:toefl/pages/resources/resource_sync_sheet.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

class EnrichedResourcesPage extends StatefulWidget {
  const EnrichedResourcesPage({super.key, this.initialCategory = 'ALL'});

  final String initialCategory;

  @override
  State<EnrichedResourcesPage> createState() => _EnrichedResourcesPageState();
}

class _EnrichedResourcesPageState extends State<EnrichedResourcesPage> {
  final _repo = ResourceRepository.instance;
  final _searchController = TextEditingController();

  List<ResourceDocument> _docs = [];
  String _selectedCategory = 'ALL';
  String _selectedLevel = 'TOUS';
  bool _loading = true;

  static const _levels = ['TOUS', 'Pré-A1', 'A1', 'A2', 'B1', 'B2', 'C1'];

  @override
  void initState() {
    super.initState();
    _selectedCategory = widget.initialCategory;
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final docs = await _repo.getDocuments(
      category: _selectedCategory,
      cefrLevel: _selectedLevel,
      searchQuery: _searchController.text,
    );
    if (!mounted) return;
    setState(() {
      _docs = docs;
      _loading = false;
    });
  }

  Color _categoryColor(String cat) {
    switch (cat) {
      case ResourceCategory.officialToefl:
        return HexColor(mariner800);
      case ResourceCategory.reading:
        return HexColor('#6A5AE0');
      case ResourceCategory.listening:
        return HexColor('#FB8A00');
      case ResourceCategory.writing:
        return HexColor('#FD7366');
      case ResourceCategory.speaking:
        return HexColor('#24CE85');
      default:
        return const Color(0xFF00897B);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    final categories = ['ALL', ...ResourceCategory.all];

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: const Text(
          'Ressources Enrichies (Pré-A1→C1)',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17.5),
        ),
        actions: [
          IconButton(
            tooltip: 'Base documentaire & Synchro',
            icon: Icon(Icons.sync_rounded, color: primary),
            onPressed: () async {
              final changed = await showResourceSyncSheet(context);
              if (changed == true && mounted) {
                await _load();
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // Local search bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => _load(),
              decoration: InputDecoration(
                hintText: 'Rechercher (ex: although, despite, email, reading...)',
                prefixIcon: Icon(Icons.search_rounded, color: HexColor(neutral60)),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          _load();
                        },
                      )
                    : null,
                filled: true,
                fillColor: HexColor(neutral20),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),

          // Category chips
          SizedBox(
            height: 38,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: categories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final cat = categories[i];
                final sel = _selectedCategory == cat;
                final label = cat == 'ALL'
                    ? 'Toutes (${ResourceCategory.all.length})'
                    : ResourceCategory.labelFr(cat);
                return ChoiceChip(
                  label: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: sel ? Colors.white : HexColor(neutral90),
                    ),
                  ),
                  selected: sel,
                  selectedColor: primary,
                  onSelected: (_) {
                    setState(() => _selectedCategory = cat);
                    _load();
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 6),

          // CEFR Level chips
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _levels.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final lvl = _levels[i];
                final sel = _selectedLevel == lvl;
                return ChoiceChip(
                  label: Text(
                    lvl == 'TOUS' ? 'Tous niveaux' : lvl,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: sel ? primary : HexColor(neutral70),
                    ),
                  ),
                  selected: sel,
                  selectedColor: HexColor(mariner100),
                  onSelected: (_) {
                    setState(() => _selectedLevel = lvl);
                    _load();
                  },
                );
              },
            ),
          ),
          const Divider(height: 16),

          // Results list
          Expanded(
            child: _loading
                ? const MyToeflSkeletonPage(cardCount: 4)
                : _docs.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Aucune ressource locale trouvée pour ce filtre.\nTu peux élargir la recherche ou synchroniser de nouvelles ressources via l\'icône ↻.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: HexColor(neutral60),
                            ),
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: _docs.length,
                        itemBuilder: (_, i) {
                          final doc = _docs[i];
                          final catColor = _categoryColor(doc.category);
                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      ResourceDetailPage(documentId: doc.id),
                                ),
                              ),
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: HexColor(neutral40)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color:
                                                catColor.withValues(alpha: 0.12),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            ResourceCategory.labelFr(
                                                doc.category),
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              color: catColor,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: HexColor(neutral20),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            doc.cefrLevel,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              color: HexColor(neutral70),
                                            ),
                                          ),
                                        ),
                                        const Spacer(),
                                        Icon(Icons.offline_pin_rounded,
                                            size: 16,
                                            color: HexColor(colorSuccess)),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Hors-ligne',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: HexColor(neutral60),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      doc.title,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: HexColor(neutral90),
                                      ),
                                    ),
                                    if (doc.summaryFr.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        doc.summaryFr,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          height: 1.35,
                                          color: HexColor(neutral60),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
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
