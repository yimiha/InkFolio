import 'package:flutter_test/flutter_test.dart';
import 'package:deepcloud_mobile/core/rules/authoring/authoring_output.dart';
import 'package:deepcloud_mobile/core/rules/authoring/authoring_runtime.dart';
import 'package:deepcloud_mobile/core/rules/authoring/authoring_run_store.dart';
import 'package:deepcloud_mobile/core/rules/authoring/rule_verification.dart';
import 'package:deepcloud_mobile/core/rules/hiker_rule_draft_runner.dart';
import 'package:deepcloud_mobile/domain/models/rule.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('沙箱 home fyclass 默认分类替换', () {
    HikerRule buildRule({String? classUrl}) => HikerRule(
          id: '',
          title: '丽图污漫画-沙箱测试',
          author: 'tester',
          version: '1',
          url: 'https://litu100.xyz/comics/kk-fyclass/fypage.html',
          colType: 'movie_3',
          className: '完结&连载&单行本',
          classUrl: classUrl,
          findRule: 'js:\nsetResult([]);',
        );

    test('home 用 class_url 首项替换 fyclass 与 fypage', () {
      final r = HikerRuleDraftRunner.resolveDraftInvocation(
        rule: buildRule(classUrl: '2&1&3'),
        entry: HikerDraftEntry.home,
        page: 2,
      );
      expect(r.error, isNull);
      expect(r.currentUrl, 'https://litu100.xyz/comics/kk-2/2.html');
    });

    test('class_url 为空时保持原 URL 不变', () {
      final r = HikerRuleDraftRunner.resolveDraftInvocation(
        rule: buildRule(),
        entry: HikerDraftEntry.home,
        page: 1,
      );
      expect(r.error, isNull);
      expect(r.currentUrl, 'https://litu100.xyz/comics/kk-fyclass/1.html');
    });

    test('显式 targetUrl 且不含 fyclass 时不改动', () {
      final r = HikerRuleDraftRunner.resolveDraftInvocation(
        rule: buildRule(classUrl: '2&1&3'),
        entry: HikerDraftEntry.home,
        targetUrl: 'https://litu100.xyz/comics/kk-1/3.html',
        page: 1,
      );
      expect(r.currentUrl, 'https://litu100.xyz/comics/kk-1/3.html');
    });
  });

  group('test_rule_draft fields/maxItems 输出投影', () {
    final padding = List.filled(3000, 'a').join();
    final bigItems = List.generate(
      126,
      (i) => {
        'title': '第$i话',
        'img': 'https://img.xchina.io/comics/x/$i.webp',
        'url':
            'https://litu100.xyz/comic/id-66e718265bdf2/$i.html@lazyRule=.js:(function(){$padding})()',
        'secret': 'should-not-leak-when-projected',
      },
    );

    test('未指定 fields/maxItems 时超大 items 仍按原逻辑整块省略', () {
      final bounded = AuthoringOutput.bounded({
        'success': true,
        'items': bigItems,
        'cases': [
          {'caseId': 'default', 'items': bigItems}
        ],
      });
      expect(bounded['items'], isA<Map>());
      expect((bounded['items'] as Map)['reason'], 'OUTPUT_BUDGET');
    });

    test('AuthoringOutput.bounded 按 fields/maxItems 投影 items 与 cases[].items', () {
      final bounded = AuthoringOutput.bounded({
        'success': true,
        'itemCount': 126,
        'items': bigItems,
        'cases': [
          {'caseId': 'default', 'items': bigItems}
        ],
      }, fields: const ['title', 'img'], maxItems: 20);
      final items = bounded['items'] as List;
      expect(items.length, 20);
      expect((items.first as Map).keys.toSet(), {'title', 'img'});
      expect((items.first as Map)['title'], '第0话');
      final caseItems =
          ((bounded['cases'] as List).first as Map)['items'] as List;
      expect(caseItems.length, 20);
      expect((caseItems.first as Map).keys.toSet(), {'title', 'img'});
      expect(bounded['itemCount'], 126);
    });

    test('RuleVerification 将 args.fields/maxItems 透传到最终报告', () async {
      final store = AuthoringRunStore();
      final verification = RuleVerification(store);
      final report = await verification.run(
        rule: {
          'title': '投影测试规则',
          'url': 'https://example.invalid/',
          'version': 1,
          'find_rule': 'js: setResult([]);',
        },
        args: {
          'fields': ['title', 'img'],
          'maxItems': 3,
          'totalTimeoutMs': 60000,
        },
        runtime: AuthoringRuntime.describe(hiker: true, deepApp: true),
        execute: (_) async => {
          'success': true,
          'itemCount': 126,
          'items': bigItems,
        },
      );
      expect(report['success'], isTrue);
      final items = report['items'] as List;
      expect(items.length, 3);
      expect((items.first as Map).keys.toSet(), {'title', 'img'});
      expect(report['itemCount'], 126);
    });
  });
}
