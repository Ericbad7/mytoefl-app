import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:toefl/core/audio/natural_tts_service.dart';
import 'package:toefl/core/local/local_models.dart';
import 'package:toefl/core/resources/resource_models.dart';
import 'package:toefl/core/resources/resource_repository.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';
import 'package:toefl/widgets/modern_ui.dart';

class ResourceDetailPage extends StatefulWidget {
  const ResourceDetailPage({super.key, required this.documentId});

  final String documentId;

  @override
  State<ResourceDetailPage> createState() => _ResourceDetailPageState();
}

class _ResourceDetailPageState extends State<ResourceDetailPage> {
  final _repo = ResourceRepository.instance;
  final NaturalTtsService _tts = NaturalTtsService.instance;

  ResourceDocument? _doc;
  List<ResourceChunk> _chunks = [];
  bool _loading = true;
  bool _speaking = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _tts.ensureInitialized();

    final doc = await _repo.getDocumentById(widget.documentId);
    final chunks =
        doc != null ? await _repo.getChunksForDocument(doc.id) : <ResourceChunk>[];
    if (!mounted) return;
    setState(() {
      _doc = doc;
      _chunks = chunks;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  Future<void> _toggleSpeak() async {
    final doc = _doc;
    if (doc == null) return;
    if (_speaking) {
      await _tts.stop();
      setState(() => _speaking = false);
      return;
    }
    final textToSpeak =
        doc.contentBody.trim().isNotEmpty ? doc.contentBody : doc.summaryFr;
    if (textToSpeak.isEmpty) return;
    setState(() => _speaking = true);
    await _tts.speak(
      textToSpeak,
      onComplete: () {
        if (mounted) setState(() => _speaking = false);
      },
    );
  }

  String _licenseBadge(String mode) {
    switch (mode) {
      case 'open_full':
        return 'Libre (Hors-ligne complet)';
      case 'excerpt_and_link':
        return 'Extrait autorisé + Lien';
      default:
        return 'Métadonnées & Synthèse';
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: HexColor(neutral90),
        title: const Text(
          'Ressource Pédagogique',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: [
          if (_doc != null)
            IconButton(
              tooltip: _speaking ? 'Arrêter la lecture' : 'Écouter (TTS)',
              icon: Icon(
                _speaking ? Icons.stop_circle_rounded : Icons.volume_up_rounded,
                color: _speaking ? Colors.red : primary,
              ),
              onPressed: _toggleSpeak,
            ),
        ],
      ),
      body: _loading
          ? const MyToeflSkeletonPage(cardCount: 3)
          : _doc == null
              ? const Center(child: Text('Ressource introuvable.'))
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Badges
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _pill(
                            ResourceCategory.labelFr(_doc!.category),
                            HexColor(mariner100),
                            HexColor(mariner900),
                          ),
                          _pill(
                            'Niveau ${_doc!.cefrLevel}',
                            const Color(0xFFE8F5E9),
                            const Color(0xFF1B5E20),
                          ),
                          _pill(
                            'Cible ${ToeflScoreScale.formatBand(_doc!.targetBand)}/6',
                            const Color(0xFFEDE7F6),
                            const Color(0xFF4527A0),
                          ),
                          _pill(
                            _licenseBadge(_doc!.licenseMode),
                            HexColor(neutral20),
                            HexColor(neutral70),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        _doc!.title,
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w900,
                          color: HexColor(neutral90),
                        ),
                      ),
                      if (_doc!.summaryFr.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: HexColor(mariner50),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: HexColor(mariner200)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Synthèse pédagogique',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: primary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _doc!.summaryFr,
                                style: TextStyle(
                                  fontSize: 14,
                                  height: 1.45,
                                  color: HexColor(neutral90),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (_doc!.contentBody.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Contenu hors-ligne',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: HexColor(neutral90),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _toggleSpeak,
                              icon: Icon(
                                _speaking
                                    ? Icons.stop_rounded
                                    : Icons.headphones_rounded,
                                size: 18,
                              ),
                              label: Text(_speaking ? 'Stop' : 'Écouter TTS'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        SelectableText(
                          _doc!.contentBody,
                          style: TextStyle(
                            fontSize: 14.5,
                            height: 1.55,
                            color: HexColor(neutral90),
                          ),
                        ),
                      ],
                      if (_chunks.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        Text(
                          'Points clés indexés (RAG Coach IA)',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: HexColor(neutral90),
                          ),
                        ),
                        const SizedBox(height: 8),
                        ..._chunks.map(
                          (c) => Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: HexColor(neutral20),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (c.heading.isNotEmpty)
                                  Text(
                                    c.heading,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: primary,
                                    ),
                                  ),
                                const SizedBox(height: 4),
                                Text(
                                  c.chunkText,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    height: 1.4,
                                    color: HexColor(neutral90),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (_doc!.tags.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _doc!.tags
                              .map((t) => _pill(
                                    '#$t',
                                    HexColor(neutral20),
                                    HexColor(neutral60),
                                  ))
                              .toList(),
                        ),
                      ],
                      const SizedBox(height: 20),
                      // Provenance & Rights footer
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: HexColor(neutral40)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Provenance & Validation',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: HexColor(neutral90),
                              ),
                            ),
                            const SizedBox(height: 6),
                            if (_doc!.attribution.isNotEmpty)
                              Text(
                                'Source : ${_doc!.attribution}',
                                style: TextStyle(
                                    fontSize: 12.5, color: HexColor(neutral70)),
                              ),
                            Text(
                              'Qualité : ${(_doc!.qualityScore * 100).round()} % • Hors-ligne : Oui',
                              style: TextStyle(
                                  fontSize: 12, color: HexColor(neutral60)),
                            ),
                            if (_doc!.url.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              InkWell(
                                onTap: () {
                                  Clipboard.setData(
                                      ClipboardData(text: _doc!.url));
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Lien source copié !'),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                },
                                child: Row(
                                  children: [
                                    Icon(Icons.link_rounded,
                                        size: 16, color: primary),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        _doc!.url,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: primary,
                                          decoration: TextDecoration.underline,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _pill(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}
