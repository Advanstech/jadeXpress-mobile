import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

typedef Json = Map<String, dynamic>;

/// Product photos are not hosted by the API — they are static assets of the
/// customer storefront (`enter_/public/products/…`). The catalogue stores them
/// as relative paths like `/products/now-psyllium-husk-powder-340g.png`, so a
/// native client must absolutise them against the storefront origin.
///
/// Override with:
///   flutter run --dart-define=STOREFRONT_BASE_URL=https://example.com
String get storefrontBaseUrl {
  const override = String.fromEnvironment('STOREFRONT_BASE_URL');
  if (override.isNotEmpty) {
    return override.endsWith('/')
        ? override.substring(0, override.length - 1)
        : override;
  }
  return 'https://jade-xpress-online.vercel.app';
}

/// Best image URL for a product row, or null when the catalogue has none.
/// `imageUrl` wins; the `images` array is the fallback (it mirrors the same
/// asset in most rows). Handles both relative and already-absolute values.
String? resolveProductImageUrl(Json row) {
  final candidates = <dynamic>[
    row['imageUrl'],
    if (row['images'] is List) ...(row['images'] as List),
  ];
  for (final candidate in candidates) {
    if (candidate is! String) continue;
    final trimmed = candidate.trim();
    if (trimmed.isEmpty) continue;
    // A handful of catalogue rows carry the photo inline as a data URI —
    // self-contained, so it must never be absolutised or fetched.
    if (trimmed.startsWith('data:')) return trimmed;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('/')) return '$storefrontBaseUrl$trimmed';
    return '$storefrontBaseUrl/$trimmed';
  }
  return null;
}

/// Network product photo with a branded placeholder while loading and when
/// the asset is missing or the row has no image at all.
class ProductImage extends StatelessWidget {
  const ProductImage({
    super.key,
    required this.row,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius = 0,
    this.cacheWidth,
  });

  final Json row;
  final double? width;
  final double? height;
  final BoxFit fit;
  final double borderRadius;
  final int? cacheWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final url = resolveProductImageUrl(row);
    final placeholder = _ImagePlaceholder(
      width: width,
      height: height,
      borderRadius: borderRadius,
    );
    if (url == null) return placeholder;
    if (url.startsWith('data:')) {
      // Inline photo: decode once and render from memory — no network at all.
      try {
        final bytes = base64Decode(url.substring(url.indexOf(',') + 1));
        return ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: Image.memory(
            bytes,
            width: width,
            height: height,
            fit: fit,
            cacheWidth: cacheWidth,
            errorBuilder: (_, _, _) => placeholder,
          ),
        );
      } catch (_) {
        return placeholder;
      }
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Image.network(
        url,
        width: width,
        height: height,
        fit: fit,
        cacheWidth: cacheWidth,
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return Container(
            width: width,
            height: height,
            color: colors.surfaceAlt,
            child: const Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        },
        errorBuilder: (_, _, _) => placeholder,
      ),
    );
  }
}

class _ImagePlaceholder extends StatelessWidget {
  const _ImagePlaceholder({this.width, this.height, this.borderRadius = 0});

  final double? width;
  final double? height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Center(
        child: Icon(
          Icons.medication_liquid_outlined,
          color: colors.primary,
          size: (width != null && width! < 60) ? 20 : 30,
        ),
      ),
    );
  }
}
