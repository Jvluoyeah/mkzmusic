import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

const Map<String, String> kNeteaseMediaHeaders = {
  'User-Agent':
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
  'Referer': 'https://music.163.com/',
};

bool get _useDirectNetworkImage =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux);

String normalizeMusicImageUrl(String imageUrl, {int? pWidth, int? pHeight}) {
  var url = imageUrl.trim();
  if (url.isEmpty || url == 'null') return '';
  if (url.startsWith('file://')) return url;
  if (url.startsWith('http://')) {
    url = 'https://${url.substring(7)}';
  }
  if (pWidth != null && pHeight != null && !url.contains('param=')) {
    final sep = url.contains('?') ? '&' : '?';
    url = '$url${sep}param=${pWidth}y$pHeight';
  }
  return url;
}

ImageProvider buildCachedImageProvider(
  String imageUrl, {
  int? pWidth,
  int? pHeight,
}) {
  final url = normalizeMusicImageUrl(imageUrl, pWidth: pWidth, pHeight: pHeight);
  if (url.startsWith('file://')) {
    return FileImage(File(Uri.parse(url).toFilePath()));
  }
  if (_useDirectNetworkImage) {
    return NetworkImage(url, headers: kNeteaseMediaHeaders);
  }
  return CachedNetworkImageProvider(url, headers: kNeteaseMediaHeaders);
}

class CachedImage extends StatelessWidget {
  final String imageUrl;
  final double? width;
  final double? height;
  final double borderRadius;
  final BoxFit fit;
  final Widget? placeholder;
  final Widget? errorWidget;
  final int pWidth;
  final int pHeight;
  final String? cacheKey;
  final FilterQuality filterQuality;
  final double? opacity;

  const CachedImage({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.borderRadius = 8.0,
    this.fit = BoxFit.cover,
    this.placeholder,
    this.errorWidget,
    this.pWidth = 500,
    this.pHeight = 500,
    this.cacheKey,
    this.filterQuality = FilterQuality.low,
    this.opacity,
  });

  Widget _buildImage(BuildContext context) {
    final resolvedUrl =
        normalizeMusicImageUrl(imageUrl, pWidth: pWidth, pHeight: pHeight);
    if (resolvedUrl.isEmpty) {
      return _defaultPlaceholder(context);
    }

    if (resolvedUrl.startsWith('file://')) {
      return Image.file(
        File(Uri.parse(resolvedUrl).toFilePath()),
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (context, error, stackTrace) =>
            errorWidget ?? _defaultErrorWidget(context),
      );
    }

    if (_useDirectNetworkImage) {
      return Image.network(
        resolvedUrl,
        headers: kNeteaseMediaHeaders,
        width: width,
        height: height,
        fit: fit,
        filterQuality: filterQuality,
        opacity: opacity != null ? AlwaysStoppedAnimation<double>(opacity!) : null,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return placeholder ?? _defaultPlaceholder(context);
        },
        errorBuilder: (context, error, stackTrace) =>
            errorWidget ?? _defaultErrorWidget(context),
      );
    }

    return CachedNetworkImage(
      imageUrl: resolvedUrl,
      cacheKey: cacheKey,
      httpHeaders: kNeteaseMediaHeaders,
      width: width,
      height: height,
      fit: fit,
      filterQuality: filterQuality,
      placeholder: (context, url) => placeholder ?? _defaultPlaceholder(context),
      errorWidget: (context, url, error) =>
          errorWidget ?? _defaultErrorWidget(context),
      fadeInDuration: const Duration(milliseconds: 250),
      fadeOutDuration: const Duration(milliseconds: 180),
    );
  }

  @override
  Widget build(BuildContext context) {
    final image = _buildImage(context);
    if (borderRadius == 0) {
      return image;
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: image,
    );
  }

  Widget _defaultPlaceholder(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: height,
      color: cs.surfaceContainerHighest,
      child: Center(
        child: Icon(
          HugeIconsStroke.musicNote01,
          color: cs.onSurfaceVariant.withAlpha(120),
        ),
      ),
    );
  }

  Widget _defaultErrorWidget(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: height,
      color: cs.surfaceContainerHighest,
      child: Center(
        child: Icon(
          HugeIconsStroke.image01,
          color: cs.onSurfaceVariant.withAlpha(140),
        ),
      ),
    );
  }
}
