import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

/// Warm terracotta Papry's Kitchen monogram badge.
class BrandMark extends StatelessWidget {
  final double size;

  const BrandMark({super.key, this.size = 38});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppTheme.primary,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.restaurant_menu_rounded,
        color: Colors.white,
        size: size * 0.56,
      ),
    );
  }
}

/// Fast cached product photo thumbnail with graceful food placeholder.
class ProductThumbnail extends StatelessWidget {
  final String? thumbPath;
  final String? fullPath;
  final String name;
  final double? width;
  final double? height;
  final BorderRadius borderRadius;
  final int cacheWidth;

  const ProductThumbnail({
    super.key,
    required this.name,
    this.thumbPath,
    this.fullPath,
    this.width,
    this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(10)),
    this.cacheWidth = 280,
  });

  @override
  Widget build(BuildContext context) {
    File? file;
    if (thumbPath != null && thumbPath!.isNotEmpty) {
      final candidate = File(thumbPath!);
      if (candidate.existsSync()) file = candidate;
    }
    if (file == null && fullPath != null && fullPath!.isNotEmpty) {
      final candidate = File(fullPath!);
      if (candidate.existsSync()) file = candidate;
    }

    return ClipRRect(
      borderRadius: borderRadius,
      child: Container(
        width: width,
        height: height,
        color: AppTheme.surfaceMuted,
        child: file != null
            ? Image.file(
                file,
                fit: BoxFit.cover,
                cacheWidth: cacheWidth,
                errorBuilder: (_, _, _) => _placeholder(),
              )
            : _placeholder(),
      ),
    );
  }

  Widget _placeholder() {
    final trimmed = name.trim();
    final initials = trimmed.isEmpty
        ? 'PK'
        : trimmed
            .split(RegExp(r'\s+'))
            .take(2)
            .map((w) => w.isNotEmpty ? w[0].toUpperCase() : '')
            .join();
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.fastfood_outlined,
            color: AppTheme.primaryDark,
            size: 26,
          ),
          const SizedBox(height: 2),
          Text(
            initials,
            style: const TextStyle(
              color: AppTheme.primaryDark,
              fontWeight: FontWeight.w700,
              fontSize: 12,
              letterSpacing: 0.6,
            ),
          ),
        ],
      ),
    );
  }
}

/// High-contrast stock status badge readable under bright fair lighting.
class StockBadge extends StatelessWidget {
  final int stock;
  final int threshold;
  final String unitLabel;
  final bool compact;

  const StockBadge({
    super.key,
    required this.stock,
    required this.threshold,
    required this.unitLabel,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    final String text;

    if (stock <= 0) {
      bg = AppTheme.dangerSoft;
      fg = AppTheme.danger;
      text = stock < 0 ? 'Over: $stock' : 'Sold Out';
    } else if (stock <= threshold) {
      bg = AppTheme.warningSoft;
      fg = AppTheme.warning;
      text = compact ? 'Low: $stock' : 'Low: $stock $unitLabel';
    } else {
      bg = AppTheme.profitSoft;
      fg = AppTheme.profit;
      text = compact ? '$stock left' : '$stock $unitLabel';
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 9,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: AppTheme.tabularNumber.copyWith(
          color: fg,
          fontSize: compact ? 11 : 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
