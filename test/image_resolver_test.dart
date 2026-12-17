import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:veloxmd/services/image_resolver.dart';

void main() {
  group('ImageResolver', () {
    test('resolves relative paths against basePath without trailing slash', () {
      final result = ImageResolver.resolve(
        'capturas-presupuesto/01-home-mobile-hero.png',
        basePath: '/tmp/project',
      );
      expect(result, isA<LocalFileImage>());
      expect(
        (result! as LocalFileImage).path,
        p.normalize('/tmp/project/capturas-presupuesto/01-home-mobile-hero.png'),
      );
    });

    test('resolves relative paths with ./ and ../', () {
      final result = ImageResolver.resolve(
        '../images/logo.png',
        basePath: '/tmp/project/docs',
      );
      expect(result, isA<LocalFileImage>());
      expect(
        (result! as LocalFileImage).path,
        p.normalize('/tmp/project/images/logo.png'),
      );
    });

    test('decodes percent-encoded local paths and strips query strings', () {
      final result = ImageResolver.resolve(
        'my%20folder/photo%201.png?v=2',
        basePath: '/tmp/project',
      );
      expect(result, isA<LocalFileImage>());
      expect(
        (result! as LocalFileImage).path,
        p.normalize('/tmp/project/my folder/photo 1.png'),
      );
    });

    test('preserves absolute paths', () {
      final result = ImageResolver.resolve(
        '/var/data/banner.png',
        basePath: '/tmp/project',
      );
      expect(result, isA<LocalFileImage>());
      expect((result! as LocalFileImage).path, '/var/data/banner.png');
    });

    test('resolves file:// URIs', () {
      final result = ImageResolver.resolve(
        'file:///tmp/my%20dir/pic.png',
        basePath: '/other',
      );
      expect(result, isA<LocalFileImage>());
      expect((result! as LocalFileImage).path, '/tmp/my dir/pic.png');
    });

    test('resolves http and https URLs', () {
      final result = ImageResolver.resolve('https://example.com/a.png');
      expect(result, isA<NetworkImageTarget>());
      expect(
        (result! as NetworkImageTarget).uri,
        Uri.parse('https://example.com/a.png'),
      );
    });

    test('resolves data URIs', () {
      const dataUri =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
      final result = ImageResolver.resolve(dataUri);
      expect(result, isA<DataUriImage>());
      expect((result! as DataUriImage).uriData.mimeType, 'image/png');
    });

    test('resolves resource URIs', () {
      final result = ImageResolver.resolve('resource:assets/icon.png');
      expect(result, isA<ResourceImageTarget>());
      expect((result! as ResourceImageTarget).path, 'assets/icon.png');
    });

    test('parses #WxH size fragment when width/height not passed explicitly', () {
      final result = ImageResolver.resolve(
        'img.png#200x400',
        basePath: '/tmp',
      );
      expect(result, isA<LocalFileImage>());
      expect((result! as LocalFileImage).path, p.normalize('/tmp/img.png'));
      expect(result.width, 200);
      expect(result.height, 400);
    });

    test('returns null for empty input', () {
      expect(ImageResolver.resolve(''), isNull);
      expect(ImageResolver.resolve('   '), isNull);
    });
  });
}
