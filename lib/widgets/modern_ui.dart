import 'package:flutter/material.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:toefl/utils/colors.dart';
import 'package:toefl/utils/hex_color.dart';

/// Unified modern animated loader replacing Flutter's default CircularProgressIndicator.
class MyToeflLoader extends StatelessWidget {
  const MyToeflLoader({
    super.key,
    this.size = 42,
    this.color,
    this.label,
    this.compact = false,
  });

  final double size;
  final Color? color;
  final String? label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? HexColor(mariner700);
    if (compact) {
      return LoadingAnimationWidget.threeArchedCircle(
        color: accent,
        size: size,
      );
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: HexColor(mariner100),
              ),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.08),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: LoadingAnimationWidget.staggeredDotsWave(
              color: accent,
              size: size,
            ),
          ),
          if (label != null && label!.trim().isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              label!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: HexColor(neutral60),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Sleek inline animated loader for inside buttons, badges & list tiles.
class MyToeflInlineLoader extends StatelessWidget {
  const MyToeflInlineLoader({
    super.key,
    this.size = 18,
    this.color = Colors.white,
  });

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return LoadingAnimationWidget.threeArchedCircle(
      color: color,
      size: size,
    );
  }
}

/// Modern shimmer skeleton placeholder for full-screen page loads (Dashboard, Hub, Profile, Courses).
class MyToeflSkeletonPage extends StatelessWidget {
  const MyToeflSkeletonPage({super.key, this.cardCount = 4});

  final int cardCount;

  @override
  Widget build(BuildContext context) {
    return Skeletonizer(
      enabled: true,
      effect: ShimmerEffect(
        baseColor: const Color(0xFFE9EEF5),
        highlightColor: const Color(0xFFF8FAFD),
        duration: const Duration(milliseconds: 1150),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        physics: const NeverScrollableScrollPhysics(),
        children: [
          Row(
            children: [
              const Bone.circle(size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Bone.text(words: 2, fontSize: 18),
                    SizedBox(height: 6),
                    Bone.text(words: 4, fontSize: 12),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            height: 112,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            padding: const EdgeInsets.all(16),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Bone.text(words: 3, fontSize: 14),
                Bone.text(words: 5, fontSize: 18),
                Bone.text(words: 6, fontSize: 11),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ...List.generate(
            cardCount,
            (_) => Container(
              height: 74,
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: const Row(
                children: [
                  Bone.square(
                    size: 42,
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Bone.text(words: 3, fontSize: 14),
                        SizedBox(height: 6),
                        Bone.text(words: 5, fontSize: 11),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Modern reusable empty-state card with crisp Lucide icon halo.
class MyToeflEmptyState extends StatelessWidget {
  const MyToeflEmptyState({
    super.key,
    required this.title,
    required this.subtitle,
    this.icon = LucideIcons.sparkles,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final primary = HexColor(mariner700);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: HexColor(mariner50),
                shape: BoxShape.circle,
                border: Border.all(color: HexColor(mariner100), width: 1.5),
              ),
              child: Icon(icon, size: 30, color: primary),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: HexColor(neutral90),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: HexColor(neutral60),
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: onAction,
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                ),
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
