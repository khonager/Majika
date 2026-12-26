import 'package:flutter_test/flutter_test.dart';
import 'package:majika/core/storage/offline_csv.dart';

const header = 'title,medium,rating,tags\n';

Matcher errorOn(int row) => throwsA(
  isA<FormatException>().having(
    (error) => error.message,
    'message',
    startsWith('Row $row: '),
  ),
);

void main() {
  test('reads reordered columns, quoted commas, escaped quotes and BOM', () {
    final titles = parseOfflineCsv(
      '\ufeff"Rating",TAGS, Title ,Medium\r\n'
      '5, "Quiet | Time, loops | quiet", "North, ""Star"" 🌙", gAMe\r\n'
      '\r\n'
      ',quiet, North Star , Book',
    );
    expect(titles, hasLength(2));
    expect(titles.first.title, 'North, "Star" 🌙');
    expect(titles.first.medium, 'Game');
    expect(titles.first.tags, ['quiet', 'time, loops']);
    expect(titles.first.rating, 5);
    expect(titles.last.title, 'North Star');
    expect(titles.last.rating, isNull);
  });

  test('keeps adaptations separate and accepts all six media', () {
    final titles = parseOfflineCsv(
      '${header}Beacon,film,1,cozy\rBeacon,tv,2,cozy\rBeacon,anime,3,cozy\r'
      'Beacon,manga,4,cozy\rBeacon,game,5,cozy\rBeacon,book, ,cozy\r',
    );
    expect(titles.map((t) => t.medium), [
      'Film',
      'TV',
      'Anime',
      'Manga',
      'Game',
      'Book',
    ]);
    expect(titles.map((t) => t.rating), [1, 2, 3, 4, 5, null]);
  });

  test('rejects empty input and incomplete or duplicate headers', () {
    for (final empty in ['', '\ufeff\n  \n', header]) {
      expect(() => parseOfflineCsv(empty), throwsFormatException);
    }
    for (final bad in [
      'title,medium,rating',
      'title,medium,rating,Rating',
      'title,medium,rating,other',
      'title,medium,rating,tags,extra',
    ]) {
      expect(() => parseOfflineCsv('$bad\nA,Book,5,sky'), errorOn(1));
    }
  });

  test('rejects a bad row after valid ones without returning partial data', () {
    for (final bad in [
      ' a ,BOOK, ,forest',
      'B,Book,2',
      'B,Book,2,forest,extra',
      'B,unknown,3,forest',
      ',Book,3,forest',
      'B,Book,3,',
      'B,Book,3,forest| |snow',
      'B,Book,3,${'x' * 41}',
      'B,Book,3,${List.generate(17, (i) => i).join('|')}',
      '${'x' * 161},Book,3,forest',
      for (final rating in ['0', '6', '2.5', '-2', '4e0', 'NaN', '0x3'])
        'B,Book,$rating,forest',
      'B"x,Book,3,forest',
      '"B"x,Book,3,forest',
      '"B,Book,3,forest',
      'B,Book,3,"forest""',
    ]) {
      expect(
        () => parseOfflineCsv('${header}A,Book,5,snow\n\n$bad'),
        errorOn(4),
        reason: bad,
      );
    }
  });

  test('counts physical lines through quoted newlines', () {
    expect(
      () => parseOfflineCsv(
        '${header}A,Book,5,"snow|\r\nforest"\r\nB,TV,0,forest',
      ),
      errorOn(4),
    );
  });

  test('enforces input and title limits at their exact boundaries', () {
    final full = header + List.generate(500, (i) => '$i,TV,,tag\n').join();
    final padded = full.padRight(256 * 1024);
    expect(parseOfflineCsv(padded), hasLength(500));
    expect(() => parseOfflineCsv('$padded '), throwsFormatException);
    expect(() => parseOfflineCsv('${full}501,TV,,tag'), errorOn(502));
  });
}
