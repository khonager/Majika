import 'package:majika/core/models/offline_title.dart';

/// Parse the entire paste before the caller can apply any changes.
/// Row numbers refer to the first physical line of each record.
List<OfflineTitle> parseOfflineCsv(String text) {
  if (text.length > 256 * 1024) {
    throw const FormatException('Import up to 262,144 characters at a time.');
  }

  const columns = {'title', 'medium', 'rating', 'tags'};
  List<String>? header;
  final titles = <OfflineTitle>[];
  final keys = <String>{};
  for (final (row, fields) in _rows(text)) {
    if (header == null) {
      header = fields.map((field) => field.toLowerCase()).toList();
      if (header.length != columns.length ||
          !header.toSet().containsAll(columns)) {
        throw _error(row, 'Use the header title,medium,rating,tags.');
      }
      continue;
    }
    if (fields.length != columns.length) {
      throw _error(
        row,
        'Expected four columns. Quote fields containing commas.',
      );
    }
    if (titles.length == 500) {
      throw _error(row, 'Import up to 500 titles at a time.');
    }

    final values = Map.fromIterables(header, fields);
    final rating = values['rating']!;
    if (rating.isNotEmpty && !RegExp(r'^[1-5]$').hasMatch(rating)) {
      throw _error(row, 'Use a rating from 1 to 5 or leave it blank.');
    }
    final OfflineTitle title;
    try {
      title = OfflineTitle(
        title: values['title']!,
        medium: values['medium']!,
        rating: int.tryParse(rating),
        tags: values['tags']!.split('|'),
      );
    } on FormatException catch (error) {
      throw _error(row, error.message);
    }
    if (!keys.add(title.key)) {
      throw _error(row, 'This title and medium appear more than once.');
    }
    titles.add(title);
  }
  if (titles.isEmpty) {
    throw const FormatException('Include a header and at least one title.');
  }
  return titles;
}

FormatException _error(int row, String message) =>
    FormatException('Row $row: $message');

Iterable<(int, List<String>)> _rows(String source) sync* {
  final text = source.replaceAll(RegExp(r'\r\n?'), '\n');
  var row = 1;
  var line = 1;
  var fields = <String>[];
  final field = StringBuffer();
  var quoted = false;
  var closed = false;
  final start = text.startsWith('\ufeff') ? 1 : 0;
  // A final synthetic newline flushes a record without a trailing line break.
  for (var i = start; i <= text.length; i++) {
    final char = i == text.length ? '\n' : text[i];
    if (char == '\n') line++;
    if (quoted) {
      if (char != '"') {
        field.write(char);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        field.write('"');
        i++;
      } else {
        quoted = false;
        closed = true;
      }
    } else if (char == ',' || char == '\n') {
      final value = field.toString().trim();
      field.clear();
      if (char == ',' && fields.length == 3) {
        throw _error(
          row,
          'Expected four columns. Quote fields containing commas.',
        );
      }
      if (char == ',') {
        fields.add(value);
      } else {
        if (fields.isNotEmpty || value.isNotEmpty || closed) {
          yield (row, [...fields, value]);
          fields = <String>[];
        }
        row = line;
      }
      closed = false;
    } else if (closed) {
      if (char != ' ' && char != '\t') {
        throw _error(row, 'Unexpected text after a closing quote.');
      }
    } else if (char == '"') {
      if (field.toString().trim().isNotEmpty) {
        throw _error(
          row,
          'Quote the entire field and double any inner quotes.',
        );
      }
      field.clear();
      quoted = true;
    } else {
      field.write(char);
    }
  }
  if (quoted) throw _error(row, 'Missing closing quote.');
}
