import 'package:audiobook/web/parse_template.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const base = ParseTemplate(
      templateId: 't1', matchHost: 'example.com', container: '#chapter');

  test('accepts a valid fenced answer', () {
    final t = base.proposeFromModel(
        '```json\n{"container":"div.story > article","remove":[".ad","#share"]}\n```');
    expect(t.container, 'div.story > article');
    expect(t.version, 2);
  });

  test('rejects nth-child, pseudo, regex, url and unknown keys', () {
    for (final bad in [
      '{"container":"div:nth-child(7)"}',
      '{"container":"p:has(a)"}',
      '{"regex":".*"}',
      '{"fetch":"http://evil.example"}',
      '{"container":"a[href=http://x]:hover"}',
      '{"container":"x; script"}',
      '{"remove":"not a list"}',
      '{"api_field_path":"data.Chapter..x"}',
      'not json',
    ]) {
      expect(() => base.proposeFromModel(bad), throwsA(isA<TemplateError>()),
          reason: bad);
    }
  });

  test('immutable keys cannot change', () {
    expect(() => base.proposeFromModel('{"template_id":"other"}'),
        throwsA(isA<TemplateError>()));
    expect(() => base.proposeFromModel('{"match_host":"evil.com"}'),
        throwsA(isA<TemplateError>()));
    expect(base.proposeFromModel('{"template_id":"t1","container":"#c2"}').container,
        '#c2');
  });

  test('json paths stay case-sensitive', () {
    final t = base.proposeFromModel('{"api_field_path":"Data.Chapter.Content"}');
    expect(t.apiFieldPath, 'Data.Chapter.Content');
  });

  test('compare-and-swap and rollback', () {
    final h = TemplateHistory(base);
    final a = base.proposeFromModel('{"container":"#a"}');
    final b = base.proposeFromModel('{"container":"#b"}');
    expect(h.apply(a, expectedVersion: 1), isTrue);
    expect(h.apply(b, expectedVersion: 1), isFalse); // lost the race
    h.rollbackTo(1);
    expect(h.current.container, '#chapter');
    expect(h.versions.length, 3);
  });
}
