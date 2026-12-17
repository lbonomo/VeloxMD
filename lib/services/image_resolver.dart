import 'package:path/path.dart' as p;

/// Result of resolving a Markdown image source against a document's base directory.
sealed class ResolvedImage {
  const ResolvedImage({this.width, this.height});

  final double? width;
  final double? height;
}

/// An image located on the local filesystem at [path].
class LocalFileImage extends ResolvedImage {
  const LocalFileImage(this.path, {super.width, super.height});

  final String path;
}

/// A remote image referenced by an `http` or `https` [uri].
class NetworkImageTarget extends ResolvedImage {
  const NetworkImageTarget(this.uri, {super.width, super.height});

  final Uri uri;
}

/// An inline `data:` URI image.
class DataUriImage extends ResolvedImage {
  const DataUriImage(this.uriData, {super.width, super.height});

  final UriData uriData;
}

/// A bundled Flutter asset referenced via the `resource:` scheme.
class ResourceImageTarget extends ResolvedImage {
  const ResourceImageTarget(this.path, {super.width, super.height});

  final String path;
}

/// Resolves Markdown image `src` strings and URIs into a [ResolvedImage].
///
/// Shared by the Markdown preview widget and PDF exporter so relative paths,
/// `file://` URIs, percent-encoding, and optional `#WxH` size fragments are
/// handled consistently.
class ImageResolver {
  ImageResolver._();

  static final _schemePattern = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]+):');

  /// Resolves [src] relative to [basePath].
  ///
  /// Returns `null` if [src] is empty or cannot be parsed.
  static ResolvedImage? resolve(
    String src, {
    String? basePath,
    double? width,
    double? height,
  }) {
    final trimmed = src.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.toLowerCase().startsWith('data:')) {
      final uri = Uri.tryParse(trimmed);
      final data = uri?.data;
      if (data == null) return null;
      return DataUriImage(data, width: width, height: height);
    }

    var pathPart = trimmed;
    var parsedWidth = width;
    var parsedHeight = height;

    final hashIndex = trimmed.indexOf('#');
    if (hashIndex != -1) {
      pathPart = trimmed.substring(0, hashIndex);
      final fragment = trimmed.substring(hashIndex + 1);
      final dimensions = fragment.split('x');
      if (dimensions.length == 2) {
        parsedWidth ??= double.tryParse(dimensions[0]);
        parsedHeight ??= double.tryParse(dimensions[1]);
      }
    }

    if (pathPart.isEmpty) return null;

    final schemeMatch = _schemePattern.firstMatch(pathPart);
    final scheme = schemeMatch?.group(1)?.toLowerCase();

    if (scheme == 'http' || scheme == 'https') {
      final uri = Uri.tryParse(pathPart);
      if (uri == null) return null;
      return NetworkImageTarget(uri, width: parsedWidth, height: parsedHeight);
    }

    if (scheme == 'resource') {
      final uri = Uri.tryParse(pathPart);
      if (uri == null) return null;
      return ResourceImageTarget(
        uri.path,
        width: parsedWidth,
        height: parsedHeight,
      );
    }

    if (scheme == 'file') {
      final uri = Uri.tryParse(pathPart);
      if (uri == null) return null;
      try {
        return LocalFileImage(
          uri.toFilePath(),
          width: parsedWidth,
          height: parsedHeight,
        );
      } on UnsupportedError {
        return null;
      }
    }

    // Treat as a local filesystem path (relative or absolute).
    final withoutQuery = pathPart.split('?').first;
    final decoded = _decode(withoutQuery);
    if (decoded.isEmpty) return null;

    final resolvedPath = p.normalize(
      !p.isAbsolute(decoded) && basePath != null && basePath.isNotEmpty
          ? p.join(basePath, decoded)
          : decoded,
    );

    return LocalFileImage(
      resolvedPath,
      width: parsedWidth,
      height: parsedHeight,
    );
  }

  static String _decode(String value) {
    try {
      return Uri.decodeFull(value);
    } on ArgumentError {
      return value;
    }
  }
}
