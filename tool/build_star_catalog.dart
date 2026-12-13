import 'dart:convert';
import 'dart:io';

// Download the HYG v4.2 archive linked in assets/sky/LICENSE.txt to build/ first.
Future<void> main() async {
  final lines = File('build/hygdata_v42.csv.gz')
      .openRead()
      .transform(gzip.decoder)
      .transform(utf8.decoder)
      .transform(const LineSplitter());
  final stars = <({double magnitude, String row})>[];
  await for (final line in lines.skip(1)) {
    // This release has no embedded commas in any of its 37 fields.
    final fields = line.split(',');
    if (fields.length != 37) throw FormatException('Unexpected HYG row', line);
    if (fields[0] == '0' || fields[16].isEmpty) continue;
    stars.add((
      magnitude: double.parse(fields[13]),
      row: [fields[7], fields[8], fields[13], fields[16]].join(','),
    ));
  }
  stars.sort((a, b) {
    final order = a.magnitude.compareTo(b.magnitude);
    return order == 0 ? a.row.compareTo(b.row) : order;
  });
  final output = StringBuffer('ra,dec,mag,ci\n');
  for (final star in stars.take(500)) {
    output.writeln(star.row);
  }
  await File('assets/sky/bright_stars.csv').writeAsString(output.toString());
}
