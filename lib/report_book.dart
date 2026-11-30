import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';

const _sheetNs = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _relNs =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _packageNs = 'http://schemas.openxmlformats.org/package/2006';

String xml(String value) => const HtmlEscape(HtmlEscapeMode.attribute).convert(
  value.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]'), ''),
);

String column(int index) {
  var name = '';
  while (index > 0) {
    index--;
    name = String.fromCharCode(65 + index % 26) + name;
    index ~/= 26;
  }
  return name;
}

typedef Formula = ({String expression, num cached});

class ReportBook {
  ReportBook(Uint8List layout) {
    for (final part in ZipDecoder().decodeBytes(layout)) {
      if (part.name == 'layout.json') {
        final json = jsonDecode(utf8.decode(part.content as List<int>)) as Map;
        styles = (json['rows'] as Map).cast<String, List<dynamic>>();
        widths = (json['widths'] as List).cast<num>();
        sizes = (json['sizes'] as Map).cast<String, num>();
        wrapped = (json['wrapped'] as Map).cast<String, int>();
        paper = json['paper'].toString();
        orientation = json['orientation'] as String;
        margins = (json['margins'] as Map).cast<String, num>();
      } else {
        _archive.addFile(part);
      }
    }
  }

  late final Map<String, List<dynamic>> styles;
  late final List<num> widths;
  late final Map<String, num> sizes;
  late final Map<String, int> wrapped;
  late final String paper;
  late final String orientation;
  late final Map<String, num> margins;
  final _archive = Archive();
  final sheets = <ReportSheet>[];

  ReportSheet sheet(
    String proposed,
    int headerRows, {
    List<num>? widths,
    bool hidden = false,
    String? codeName,
    int fixedColumns = 0,
    bool printAcrossPages = false,
  }) {
    final clean = proposed
        .replaceAll(RegExp(r"[\[\]:*?/\\'\x00-\x1F]"), ' ')
        .trim();
    final base = clean.isEmpty || clean.toLowerCase() == 'history'
        ? 'Лист'
        : clean;
    String truncate(int limit) {
      final text = StringBuffer();
      for (final rune in base.runes) {
        final char = String.fromCharCode(rune);
        if (text.length + char.length > limit) break;
        text.write(char);
      }
      return text.toString().trimRight();
    }

    var name = truncate(31);
    var n = 1;
    while (sheets.any((s) => s.name.toLowerCase() == name.toLowerCase())) {
      final suffix = ' ${++n}';
      name = truncate(31 - suffix.length) + suffix;
    }
    final result = ReportSheet(
      this,
      name,
      widths ?? this.widths,
      headerRows,
      hidden,
      codeName,
      fixedColumns,
      printAcrossPages,
    );
    sheets.add(result);
    return result;
  }

  void _part(String path, String content) {
    final bytes = utf8.encode(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>$content',
    );
    _archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  Uint8List finish() {
    final macro = _archive.findFile('xl/vbaProject.bin') != null;
    const mime = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
    String relation(
      String id,
      String type,
      String target, {
      String base = _relNs,
    }) => '<Relationship Id="$id" Type="$base/$type" Target="$target"/>';
    String rels(String relations) =>
        '<Relationships xmlns="$_packageNs/relationships">$relations</Relationships>';
    String override(String part, String type) =>
        '<Override PartName="/$part" ContentType="$type"/>';
    _part(
      '[Content_Types].xml',
      '<Types xmlns="$_packageNs/content-types">'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '${override('xl/workbook.xml', macro ? 'application/vnd.ms-excel.sheet.macroEnabled.main+xml' : '$mime.sheet.main+xml')}'
          '${override('xl/styles.xml', '$mime.styles+xml')}'
          '${override('xl/theme/theme1.xml', 'application/vnd.openxmlformats-officedocument.theme+xml')}'
          '${macro ? override('xl/vbaProject.bin', 'application/vnd.ms-office.vbaProject') : ''}'
          '${[for (var i = 1; i <= sheets.length; i++) override('xl/worksheets/sheet$i.xml', '$mime.worksheet+xml')].join()}'
          '</Types>',
    );
    _part(
      '_rels/.rels',
      rels(relation('rId1', 'officeDocument', 'xl/workbook.xml')),
    );
    _part(
      'xl/_rels/workbook.xml.rels',
      rels(
        [
          relation('styles', 'styles', 'styles.xml'),
          relation('theme', 'theme', 'theme/theme1.xml'),
          if (macro)
            relation(
              'vba',
              'vbaProject',
              'vbaProject.bin',
              base: 'http://schemas.microsoft.com/office/2006/relationships',
            ),
          for (var i = 1; i <= sheets.length; i++)
            relation('rId$i', 'worksheet', 'worksheets/sheet$i.xml'),
        ].join(),
      ),
    );

    final entries = StringBuffer();
    final definitions = StringBuffer();
    for (var i = 0; i < sheets.length; i++) {
      final s = sheets[i];
      final name = xml(s.name);
      final id = i + 1;
      entries.write(
        '<sheet name="$name" sheetId="$id" r:id="rId$id"${s.hidden ? ' state="hidden"' : ''}/>',
      );
      if (!s.hidden) {
        if (s.headerRows > 0) {
          final titles = [
            '&apos;$name&apos;!\$1:\$${s.headerRows}',
            if (s.printAcrossPages)
              '&apos;$name&apos;!\$A:\$${column(s.fixedColumns)}',
          ].join(',');
          definitions.write(
            '<definedName name="_xlnm.Print_Titles" localSheetId="$i">$titles</definedName>',
          );
        }
        definitions.write(
          '<definedName name="_xlnm.Print_Area" localSheetId="$i">'
          '&apos;$name&apos;!\$A\$1:\$${column(s.widths.length)}\$${s.length}</definedName>',
        );
      }
      _part('xl/worksheets/sheet$id.xml', s.finish());
    }
    _part(
      'xl/workbook.xml',
      '<workbook xmlns="$_sheetNs" xmlns:r="$_relNs">'
          '${macro ? '<workbookPr codeName="ЭтаКнига"/>' : ''}'
          '<bookViews><workbookView activeTab="0"/></bookViews>'
          '<sheets>$entries</sheets><definedNames>$definitions</definedNames>'
          '<calcPr calcId="191029"/></workbook>',
    );
    return Uint8List.fromList(ZipEncoder().encode(_archive)!);
  }
}

class ReportSheet {
  ReportSheet(
    this.book,
    this.name,
    this.widths,
    this.headerRows,
    this.hidden,
    this.codeName,
    this.fixedColumns,
    this.printAcrossPages,
  );
  final ReportBook book;
  final String name;
  final List<num> widths;
  final int headerRows;
  final bool hidden;
  final String? codeName;
  final int fixedColumns;
  final bool printAcrossPages;
  final _rows = StringBuffer();
  final _merges = <String>[];
  int length = 0;

  void merge(int first, int last, {int? fromRow}) {
    if (first != last || (fromRow != null && fromRow != length)) {
      _merges.add(
        '${column(first)}${fromRow ?? length}:${column(last)}$length',
      );
    }
  }

  void band(String value, {int style = 0, int first = 1}) {
    row(
      [for (var i = 1; i < first; i++) null, value],
      style: style,
      span: widths.length - first + 1,
    );
    merge(first, widths.length);
  }

  void row(
    List<Object?> values, {
    int style = 0,
    int span = 1,
    int? minimumHeight,
  }) {
    length++;
    final palette = book.styles['$style'] ?? const [];
    var height = minimumHeight ?? 16;
    final cells = StringBuffer();
    for (var i = 0; i < values.length; i++) {
      final value = values[i];
      final address = '${column(i + 1)}$length';
      final styleId = palette.isEmpty ? 0 : palette[min(i, palette.length - 1)];
      final displayStyle = value is String
          ? book.wrapped['$styleId'] ?? styleId
          : styleId;
      final start = '<c r="$address" s="$displayStyle"';
      switch (value) {
        case null:
          cells.write('$start/>');
        case num():
          cells.write('$start><v>$value</v></c>');
        case Formula():
          cells.write(
            '$start><f>${xml(value.expression)}</f><v>${value.cached}</v></c>',
          );
        default:
          final text = value.toString();
          final available = widths
              .skip(i)
              .take(span)
              .fold<num>(0, (a, b) => a + b);
          final size = book.sizes['$styleId'] ?? 11;
          final capacity = max(1, (available - 1) * 10 / size);
          final lines = text
              .split('\n')
              .fold(
                0,
                (total, part) =>
                    total + max(1, (part.runes.length / capacity).ceil()),
              );
          height = max(height, min(400, (lines * size * 1.5 + 4).ceil()));
          cells.write(
            '$start t="inlineStr"><is><t xml:space="preserve">${xml(text)}</t></is></c>',
          );
      }
    }
    _rows.write('<row r="$length" ht="$height" customHeight="1">$cells</row>');
  }

  String finish() {
    final setup = book.orientation;
    final margins = book.margins.entries
        .map((e) => '${e.key}="${e.value}"')
        .join(' ');
    final cols = [
      for (var i = 0; i < widths.length; i++)
        '<col min="${i + 1}" max="${i + 1}" width="${widths[i]}" customWidth="1"/>',
    ].join();
    final pane = headerRows == 0
        ? ''
        : '<pane ySplit="$headerRows"${fixedColumns > 0 ? ' xSplit="$fixedColumns"' : ''}'
              ' topLeftCell="${column(fixedColumns + 1)}${headerRows + 1}"'
              ' activePane="${fixedColumns > 0 ? 'bottomRight' : 'bottomLeft'}" state="frozen"/>';
    return '<worksheet xmlns="$_sheetNs">'
        '<sheetPr${codeName == null ? '' : ' codeName="$codeName"'}><pageSetUpPr fitToPage="1"/></sheetPr>'
        '<sheetViews><sheetView workbookViewId="0">$pane</sheetView></sheetViews>'
        '<sheetFormatPr defaultRowHeight="16"/><cols>$cols</cols><sheetData>$_rows</sheetData>'
        '${_merges.isEmpty ? '' : '<mergeCells count="${_merges.length}">${_merges.map((m) => '<mergeCell ref="$m"/>').join()}</mergeCells>'}'
        '<pageMargins $margins/><pageSetup paperSize="${book.paper}" orientation="$setup" fitToWidth="${printAcrossPages ? 0 : 1}" fitToHeight="0"/>'
        '<headerFooter><oddFooter>&amp;R&amp;P / &amp;N</oddFooter></headerFooter>'
        '</worksheet>';
  }
}
