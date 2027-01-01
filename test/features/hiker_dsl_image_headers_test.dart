import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_js/flutter_js.dart';
import 'package:deepcloud_mobile/core/download/download_media_classifier.dart';
import 'package:deepcloud_mobile/core/engine/sandbox/hiker_dsl_builder.dart';
import 'package:deepcloud_mobile/core/router/parser/navigation_action_parser.dart';
import 'package:deepcloud_mobile/presentation/pages/reader/comic_image_decryptor.dart';
import 'package:deepcloud_mobile/presentation/components/image/image_url_resolver.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const ua =
      'Mozilla/5.0 (Linux; Android 10; SM-G975F) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36';
  const baseUrl = 'https://img.xchina.io/comics/66e718265bdf2/cover.jpg?lt=3';
  const expectedSuffix =
      '@Accept=image/webp@Referer=https://litu100.xyz/@User-Agent=$ua';

  test('P0-1: \$() 保留 headers 并按固定顺序放在 @image 前，避免被多图拆分器误判为 JS 注释', () {
    final jsRuntime = getJavascriptRuntime();
    jsRuntime.evaluate(HikerDslBuilder.getJsDslShim());
    const script = r'''
      (function() {
        var u = $('', {
          'Accept': 'image/webp',
          'Referer': 'https://litu100.xyz/',
          'User-Agent': 'Mozilla/5.0 (Linux; Android 10; SM-G975F) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36'
        }).image(function() { return input; });
        return u.toString();
      })()
    ''';
    final res = jsRuntime.evaluate(script);
    expect(res.isError, isFalse);
    final suffix = res.stringResult;
    expect(suffix.startsWith('$expectedSuffix@image=.js:'), isTrue);

    final raw = '$baseUrl$suffix';
    final jsSpec = ComicImageDecryptor.splitImageAndJs(raw);
    expect(jsSpec, isNotNull);
    expect(jsSpec!.sourceUrl, '$baseUrl$expectedSuffix');
    expect(jsSpec.jsCode, contains('return input'));

    final parsed = HikerImageUrl.parse(jsSpec.sourceUrl);
    expect(parsed.url, baseUrl);
    expect(parsed.headers, isNotNull);
    expect(parsed.headers!.length, 3);
    expect(parsed.headers!['Accept'], 'image/webp');
    expect(parsed.headers!['Referer'], 'https://litu100.xyz/');
    expect(parsed.headers!['User-Agent'], ua);
    expect(parsed.hasExplicitReferer, isTrue);

    final pics = NavigationActionParser.splitPicsUrls('$raw&&$raw');
    expect(pics, hasLength(2));
    expect(pics, equals([raw, raw]));
    expect(
      DownloadMediaClassifier.pickExtension(
        url: raw,
        mediaType: DownloadMediaType.image,
      ),
      '.jpg',
    );
    jsRuntime.dispose();
  });

  test('测试串：url@image=... 后缀尾部 @Accept/@Referer/@User-Agent 拆出 3 个请求头', () {
    const raw =
        '$baseUrl@image=.js:(function(){return input;})()$expectedSuffix';
    final jsSpec = ComicImageDecryptor.splitImageAndJs(raw);
    expect(jsSpec, isNotNull);
    expect(jsSpec!.jsCode, '(function(){return input;})()');
    expect(jsSpec.sourceUrl, '$baseUrl$expectedSuffix');

    final parsed = HikerImageUrl.parse(jsSpec.sourceUrl);
    expect(parsed.url, baseUrl);
    expect(parsed.headers, isNotNull);
    expect(parsed.headers!.length, 3);
    expect(parsed.headers!['Accept'], 'image/webp');
    expect(parsed.headers!['Referer'], 'https://litu100.xyz/');
    expect(parsed.headers!['User-Agent'], ua);
    expect(parsed.hasExplicitReferer, isTrue);
  });

  test('legacy 顺序 url@image=...@Referer=https://... 多图也能正确拆分', () {
    const legacyTail =
        '@Accept=image/webp@Referer=https://litu100.xyz/@User-Agent=$ua';
    const pic1 =
        '$baseUrl@image=.js:(function(){return input;})()$legacyTail';
    const pic2 =
        '$baseUrl?page=2@image=.js:(function(){return input;})()$legacyTail';
    final pics = NavigationActionParser.splitPicsUrls('$pic1&&$pic2');
    expect(pics, equals([pic1, pic2]));
  });

  test('\$() headers 仅追加已提供且受支持的头，顺序固定 Accept/Referer/User-Agent', () {
    final jsRuntime = getJavascriptRuntime();
    jsRuntime.evaluate(HikerDslBuilder.getJsDslShim());
    const script = r'''
      (function() {
        var u = $('', {
          'user-agent': 'UA-TEST',
          'Accept': 'image/webp',
          'X-Other': 'ignored'
        }).image(function() { return input; });
        return u.toString();
      })()
    ''';
    final res = jsRuntime.evaluate(script);
    expect(res.isError, isFalse);
    expect(
        res.stringResult
            .startsWith('@Accept=image/webp@User-Agent=UA-TEST@image=.js:'),
        isTrue);
    expect(res.stringResult.contains('@Referer='), isFalse);
    expect(res.stringResult.contains('X-Other'), isFalse);
    jsRuntime.dispose();
  });

  test('普通 \$() url/title/columns 参数行为不变', () {
    final jsRuntime = getJavascriptRuntime();
    jsRuntime.evaluate(HikerDslBuilder.getJsDslShim());
    const script = r'''
      (function() {
        var a = $('https://example.invalid/a', '标题A').toString();
        var b = $('https://example.invalid/b', 2, '标题B').toString();
        return a + '|' + b;
      })()
    ''';
    final res = jsRuntime.evaluate(script);
    expect(res.isError, isFalse);
    expect(res.stringResult, 'https://example.invalid/a|https://example.invalid/b');
    jsRuntime.dispose();
  });
}
