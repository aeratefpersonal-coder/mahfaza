import 'package:flutter_test/flutter_test.dart';
import 'package:mahfazti/main.dart';

Map<String, dynamic> doc(List<Map<String, dynamic>> notes) => <String, dynamic>{'version': 1, 'notes': notes};
Map<String, dynamic> n(String id, String title) => <String, dynamic>{'id': id, 'title': title};
List<String> titles(Map<String, dynamic> d) =>
    (d['notes'] as List<dynamic>).map((dynamic x) => '${x['id']}:${x['title']}').toList();

void main() {
  test('first sync unions local and remote', () {
    final Map<String, dynamic> m = mergeSectionDocs(null, doc(<Map<String, dynamic>>[n('a', 'A')]), doc(<Map<String, dynamic>>[n('b', 'B')]));
    expect(titles(m), <String>['a:A', 'b:B']);
  });

  test('no remote yet keeps local', () {
    final Map<String, dynamic> m = mergeSectionDocs(null, doc(<Map<String, dynamic>>[n('a', 'A')]), null);
    expect(titles(m), <String>['a:A']);
  });

  test('edits on different devices both survive', () {
    final Map<String, dynamic> base = doc(<Map<String, dynamic>>[n('a', 'A'), n('b', 'B')]);
    final Map<String, dynamic> local = doc(<Map<String, dynamic>>[n('a', 'A2'), n('b', 'B')]);
    final Map<String, dynamic> remote = doc(<Map<String, dynamic>>[n('a', 'A'), n('b', 'B2'), n('c', 'C')]);
    expect(titles(mergeSectionDocs(base, local, remote)), <String>['a:A2', 'b:B2', 'c:C']);
  });

  test('deletion on one device propagates', () {
    final Map<String, dynamic> base = doc(<Map<String, dynamic>>[n('a', 'A'), n('b', 'B')]);
    final Map<String, dynamic> local = doc(<Map<String, dynamic>>[n('a', 'A')]);
    final Map<String, dynamic> remote = doc(<Map<String, dynamic>>[n('a', 'A'), n('b', 'B')]);
    expect(titles(mergeSectionDocs(base, local, remote)), <String>['a:A']);
    // والعكس: حُذف على الجهاز الآخر
    expect(titles(mergeSectionDocs(base, remote, local)), <String>['a:A']);
  });

  test('edit beats delete', () {
    final Map<String, dynamic> base = doc(<Map<String, dynamic>>[n('a', 'A')]);
    final Map<String, dynamic> local = doc(<Map<String, dynamic>>[]);
    final Map<String, dynamic> remote = doc(<Map<String, dynamic>>[n('a', 'A2')]);
    expect(titles(mergeSectionDocs(base, local, remote)), <String>['a:A2']);
  });

  test('key order from the database does not count as a change', () {
    final Map<String, dynamic> base = doc(<Map<String, dynamic>>[<String, dynamic>{'id': 'a', 'title': 'A', 'body': 'x'}]);
    final Map<String, dynamic> local = doc(<Map<String, dynamic>>[<String, dynamic>{'id': 'a', 'title': 'A2', 'body': 'x'}]);
    final Map<String, dynamic> remote = doc(<Map<String, dynamic>>[<String, dynamic>{'body': 'x', 'id': 'a', 'title': 'A'}]);
    expect(titles(mergeSectionDocs(base, local, remote)), <String>['a:A2']);
  });

  test('both edited: newer updatedAt wins', () {
    final Map<String, dynamic> base = doc(<Map<String, dynamic>>[<String, dynamic>{'id': 'a', 'title': 'A', 'updatedAt': '2026-01-01T00:00:00'}]);
    final Map<String, dynamic> local = doc(<Map<String, dynamic>>[<String, dynamic>{'id': 'a', 'title': 'L', 'updatedAt': '2026-01-02T00:00:00'}]);
    final Map<String, dynamic> remote = doc(<Map<String, dynamic>>[<String, dynamic>{'id': 'a', 'title': 'R', 'updatedAt': '2026-01-03T00:00:00'}]);
    expect(titles(mergeSectionDocs(base, local, remote)), <String>['a:R']);
  });
}
