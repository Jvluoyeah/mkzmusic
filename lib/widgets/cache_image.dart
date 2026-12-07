import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

bool get _useDirectNetworkImage =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux);

String normalizeMusicImageUrl(String imageUrl, {int? pWidth, int? pHeight}) {
  var url = imageUrl.trim();
  if (url.isEmpty) return '';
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
  if (_useDirectNetworkImage) {
    return NetworkImage(url);
  }
  return CachedNetworkImageProvider(url);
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
  });

  Widget _buildImage() {
    final resolvedUrl =
        normalizeMusicImageUrl(imageUrl, pWidth: pWidth, pHeight: pHeight);
    if (resolvedUrl.isEmpty) {
      return Container(
        height: height,
        width: width,
        color: Colors.grey.withAlpha(140),
      );
    }

    if (_useDirectNetworkImage) {
      return Image.network(
        resolvedUrl,
        width: width,
        height: height,
        fit: fit,
        cacheWidth: pWidth,
        cacheHeight: pHeight,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return placeholder ?? _defaultPlaceholder();
        },
        errorBuilder: (context, error, stackTrace) =>
            errorWidget ?? _defaultErrorWidget(),
      );
    }

    return CachedNetworkImage(
      imageUrl: resolvedUrl,
      width: width,
      height: height,
      fit: fit,
      placeholder: (context, url) => placeholder ?? _defaultPlaceholder(),
      errorWidget: (context, url, error) =>
          errorWidget ?? _defaultErrorWidget(),
      fadeInDuration: const Duration(milliseconds: 300),
      fadeOutDuration: const Duration(milliseconds: 200),
    );
  }

  @override
  Widget build(BuildContext context) {
    final image = _buildImage();
    if (borderRadius == 0) {
      return image;
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: image,
    );
  }

  Widget _defaultPlaceholder() {
    return Container(
      width: width,
      height: height,
      color: Colors.grey.shade200,
      child: const Center(child: Icon(HugeIconsStroke.image01)),
    );
  }

  Widget _defaultErrorWidget() {
    return Container(
      width: width,
      height: height,
      color: Colors.grey.shade300,
      child: const Center(child: Icon(HugeIconsStroke.image01, color: Colors.grey)),
    );
  }
}
