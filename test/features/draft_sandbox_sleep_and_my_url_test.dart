import 'package:deepcloud_mobile/core/engine/js_engine.dart';
import 'package:deepcloud_mobile/core/rules/hiker_rule_draft_runner.dart';
import 'package:deepcloud_mobile/domain/models/rule.dart';
import 'package:deepcloud_mobile/domain/models/rule_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  HikerRule buildRule({
    String url = 'hiker://empty',
    String? classUrl,
    String? searchUrl,
    String? searchFind,
    String? detailFindRule,
  }) =>
      HikerRule(
        id: 'sandbox_probe',
        title: '沙箱探针',
        url: url,
        colType: 'text_1',
        classUrl: classUrl,
        searchUrl: searchUrl,
        searchFind: searchFind,
        detailFindRule: detailFindRule ??
            "js:setResult([{title:'d',url:'hiker://empty'}]);",
        findRule: "js:setResult([{title:'h',url:'hiker://empty'}]);",
      );

  group('resolveDraftInvocation myUrl 与 MY_URL 回退', () {
    test('myUrl 优先于 targetUrl 作为 MY_URL，inputValue 仍取 targetUrl', () {
      final rule = buildRule();
      final r = HikerRuleDraftRunner.resolveDraftInvocation(
        rule: rule,
        entry: HikerDraftEntry.detail,
        targetUrl: 'https://example.com/page/2',
        myUrl: 'https://example.com/my/url',
        page: 2,
      );
      expect(r.error, isNull);
      expect(r.currentUrl, 'https://example.com/my/url');
      expect(r.myUrlSource, 'myUrl');
      expect(r.inputValue, 'https://example.com/page/2');
      expect(r.warning, isNull);
    });

    test('home 在 rule.url 为 hiker://empty 且 class_url 是 http 地址时回退首项', () {
      final rule = buildRule(
        classUrl: 'https://example.com/class/1&https://example.com/class/2',
      );
      final r = HikerRuleDraftRunner.resolveDraftInvocation(
        rule: rule,
        entry: HikerDraftEntry.home,
        page: 3,
      );
      expect(r.currentUrl, 'https://example.com/class/1');
      expect(r.myUrlSource, 'class_url');
      expect(r.warning, isNull);
    });

    test('home 无可用回退时保留 hiker://empty 并给出 warning', () {
      final rule = buildRule();
      final r = HikerRuleDraftRunner.resolveDraftInvocation(
        rule: rule,
        entry: HikerDraftEntry.home,
      );
      expect(r.currentUrl, 'hiker://empty');
      expect(r.myUrlSource, 'rule.url');
      expect(r.warning, contains('hiker://empty'));
    });

    test('search 空 search_url 且 url 为 hiker://empty 时合成带 keyword 的虚拟地址', () {
      final rule = buildRule();
      final r = HikerRuleDraftRunner.resolveDraftInvocation(
        rule: rule,
        entry: HikerDraftEntry.search,
        keyword: 'abc',
        page: 2,
      );
      expect(r.currentUrl, 'hiker://empty?keyword=abc&page=2');
      expect(r.myUrlSource, 'synthetic');
      expect(r.inputValue, 'abc');
      expect(r.warning, isNull);
    });

    test('search 分页试跑时兜底 searchOne 脚本透传 page', () {
      final rule = buildRule();
      final r = HikerRuleDraftRunner.resolveDraftInvocation(
        rule: rule,
        entry: HikerDraftEntry.search,
        keyword: 'abc',
        page: 3,
      );
      expect(r.codeToExecute, contains('searchOne(MY_RULE, MY_KEYWORD, 3)'));
    });

    test('runDraft 将 hiker://empty 告警写入 logs 且结果回显 myUrl/myUrlSource',
        () async {
      final rule = buildRule();
      Future<List<RuleItem>> stub({
        required HikerRule rule,
        required HikerDraftEntry entry,
        required String currentUrl,
        required String codeToExecute,
        required int page,
        required String keyword,
        required Map<String, dynamic>? initialPageParams,
        required Duration timeout,
      }) async =>
          const <RuleItem>[];

      final res = await HikerRuleDraftRunner.runDraft(
        rule: rule,
        entry: HikerDraftEntry.detail,
        sandboxExecutor: stub,
      );
      expect(res.success, isTrue);
      expect(res.myUrlSource, 'rule.url');
      expect(res.toJson()['myUrl'], 'hiker://empty');
      expect(res.toJson()['myUrlSource'], 'rule.url');
      expect(
          res.logs.any((l) =>
              l.contains('[sandbox][warn]') && l.contains('hiker://empty')),
          isTrue);
    });
  });

  group('沙箱 sleep 与 MY_URL 运行时', () {
    test('sleep/usleep/Thread.sleep 可用并真实阻塞，MY_URL 与温重置同步', () async {
      final rule = HikerRule(
        id: 'sleep_myurl_test',
        title: 'SleepMyUrl',
        url: 'hiker://empty',
        colType: 'text_1',
      );
      final engine = HikerJsEngine(rule: rule);
      await engine.initSandbox(
        currentUrl: 'https://example.com/list/2',
        page: 2,
        input: 'https://example.com/list/2',
      );
      final items = await engine.executeCode(r'''
js:
var sw = new Date().getTime();
var sleepType = typeof sleep;
var windowSame = (typeof window !== 'undefined') && window.sleep === sleep;
try { sleep(120); } catch (e) { sleepType = 'ERR:' + e; }
var elapsed = new Date().getTime() - sw;
var sw2 = new Date().getTime();
try { java.lang.Thread.sleep(100); } catch (e) {}
var elapsed2 = new Date().getTime() - sw2;
var sw3 = new Date().getTime();
try { usleep(60000); } catch (e) {}
var elapsed3 = new Date().getTime() - sw3;
setResult([{
  title: [String(MY_URL), sleepType, windowSame, elapsed >= 80, elapsed2 >= 60, elapsed3 >= 40].join('|'),
  url: 'hiker://empty',
  col_type: 'text_1'
}]);
''');
      expect(items, hasLength(1));
      expect(items.first.title,
          'https://example.com/list/2|function|true|true|true|true');

      await engine.initSandbox(
        currentUrl: 'https://example.com/list/9',
        page: 9,
        warmReuse: true,
      );
      final items2 = await engine.executeCode(r'''
js:
setResult([{ title: String(MY_URL) + '|' + typeof sleep, url: 'hiker://empty', col_type: 'text_1' }]);
''');
      expect(items2, hasLength(1));
      expect(items2.first.title, 'https://example.com/list/9|function');

      await engine.close();
    });
  });
}
