import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'package:archive/archive.dart';
import 'package:lexiora/modules/study_hub/domain/entities/study_task.dart';
import 'package:lexiora/modules/study_hub/domain/study_dates.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

enum PlannerExportPeriod { daily, weekly, monthly }

enum ExportFormat {
  csv,
  pdf,
  xlsx;

  String get label => switch (this) {
        ExportFormat.csv => 'CSV',
        ExportFormat.pdf => 'PDF',
        ExportFormat.xlsx => 'Excel (.xlsx)',
      };
  String get ext => switch (this) {
        ExportFormat.csv => 'csv',
        ExportFormat.pdf => 'pdf',
        ExportFormat.xlsx => 'xlsx',
      };
  String get mime => switch (this) {
        ExportFormat.csv => 'text/csv',
        ExportFormat.pdf => 'application/pdf',
        ExportFormat.xlsx =>
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      };
}

/// Generates CSV / PDF / XLSX from study sessions and shares them via the OS
/// share sheet. Pure-Dart generation (pdf + archive); no server involved.
class StudyExportService {
  const StudyExportService();

  static const List<String> _headers = <String>[
    'Date', 'Type', 'Subject', 'Topic', 'Start', 'End', 'Priority', 'Status', 'Notes',
  ];

  List<List<String>> _matrix(List<StudyTask> tasks) => <List<String>>[
        _headers,
        for (final StudyTask t in tasks)
          <String>[
            t.day,
            t.isBreak ? 'Break' : 'Session',
            t.isBreak ? t.title : t.displaySubject,
            t.topic ?? '',
            formatMinuteOfDay(t.startMinute),
            formatMinuteOfDay(t.endMinute),
            t.priority.label,
            t.isBreak ? '' : t.status.label,
            t.notes ?? '',
          ],
      ];

  /// Builds [tasks] in [format] and opens the share sheet. Returns the filename.
  Future<String> exportAndShare({
    required String title,
    required List<StudyTask> tasks,
    required ExportFormat format,
  }) async {
    final List<List<String>> rows = _matrix(tasks);
    final List<int> bytes = switch (format) {
      ExportFormat.csv => utf8.encode(_csv(rows)),
      ExportFormat.pdf => await _pdf(title, rows),
      ExportFormat.xlsx => _xlsx(rows),
    };
    final String safe =
        title.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_').toLowerCase();
    final String filename = 'darsnexa_$safe.${format.ext}';
    await shareBytes(bytes, filename, format.mime);
    return filename;
  }

  /// Writes [bytes] to a temp file and shares it (used for exports & backups).
  Future<void> shareBytes(List<int> bytes, String filename, String mime) async {
    final Directory dir = await getTemporaryDirectory();
    final File file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(file.path, mimeType: mime, name: filename)],
        subject: filename,
      ),
    );
  }

  // ── CSV ─────────────────────────────────────────────────────────────────────

  String _csv(List<List<String>> rows) =>
      rows.map((List<String> r) => r.map(_csvCell).join(',')).join('\r\n');

  String _csvCell(String v) {
    final bool needsQuote =
        v.contains(',') || v.contains('"') || v.contains('\n') || v.contains('\r');
    final String escaped = v.replaceAll('"', '""');
    return needsQuote ? '"$escaped"' : escaped;
  }


  /// Creates a planner-focused PDF grouped by calendar day. The caller passes
  /// the exact visible date range, so Daily / Weekly / Monthly exports cannot
  /// accidentally include sessions from another period.
  Future<String> exportPlannerPdfAndShare({
    required String title,
    required String startDay,
    required String endDay,
    required List<StudyTask> tasks,
    required PlannerExportPeriod period,
  }) async {
    final List<StudyTask> ordered = List<StudyTask>.of(tasks)
      ..sort((StudyTask a, StudyTask b) {
        final int dayOrder = a.day.compareTo(b.day);
        if (dayOrder != 0) return dayOrder;
        final int timeOrder =
            (a.startMinute ?? 0).compareTo(b.startMinute ?? 0);
        return timeOrder != 0 ? timeOrder : a.orderIndex.compareTo(b.orderIndex);
      });

    final Map<String, List<StudyTask>> byDay = <String, List<StudyTask>>{};
    for (final StudyTask task in ordered) {
      byDay.putIfAbsent(task.day, () => <StudyTask>[]).add(task);
    }

    final ByteData fontData = await rootBundle.load('assets/fonts/NotoNaskhArabic.ttf');
    final pw.Font plannerFont = pw.Font.ttf(fontData);
    final pw.Document document = pw.Document(
      title: title,
      author: 'DarsNexa',
      subject: 'Study Planner',
    );
    final int sessionCount =
        ordered.where((StudyTask task) => !task.isBreak).length;
    final String rangeLabel = startDay == endDay
        ? _plannerDateLabel(startDay)
        : '${_plannerDateLabel(startDay)} – ${_plannerDateLabel(endDay)}';

    document.addPage(
      pw.MultiPage(
        theme: pw.ThemeData.withFont(base: plannerFont, bold: plannerFont),
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(30, 34, 30, 36),
        footer: (pw.Context context) => pw.Container(
          alignment: pw.Alignment.centerRight,
          margin: const pw.EdgeInsets.only(top: 12),
          child: pw.Text(
            'DarsNexa Study Planner  •  ${context.pageNumber}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
          ),
        ),
        build: (pw.Context context) {
          final List<pw.Widget> content = <pw.Widget>[
            pw.Container(
              padding: const pw.EdgeInsets.all(16),
              decoration: const pw.BoxDecoration(
                color: PdfColors.blueGrey900,
                borderRadius: pw.BorderRadius.all(pw.Radius.circular(10)),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: <pw.Widget>[
                  pw.Text(
                    'DARSNEXA  /  ${period.name.toUpperCase()} PLANNER',
                    style: const pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 9,
                      letterSpacing: 1.2,
                    ),
                  ),
                  pw.SizedBox(height: 7),
                  pw.Text(
                    title,
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 21,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Text(
                    rangeLabel,
                    style: const pw.TextStyle(
                      color: PdfColors.grey300,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 12),
            pw.Row(
              children: <pw.Widget>[
                _plannerSummary('TOTAL ENTRIES', '${ordered.length}'),
                pw.SizedBox(width: 8),
                _plannerSummary('STUDY SESSIONS', '$sessionCount'),
                pw.SizedBox(width: 8),
                _plannerSummary(
                  'BREAKS',
                  '${ordered.where((StudyTask task) => task.isBreak).length}',
                ),
              ],
            ),
            pw.SizedBox(height: 18),
          ];

          if (byDay.isEmpty) {
            content.add(
              pw.Container(
                padding: const pw.EdgeInsets.all(18),
                decoration: pw.BoxDecoration(
                  color: PdfColors.grey100,
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Text('No planner entries were added for this period.'),
              ),
            );
          } else {
            for (final MapEntry<String, List<StudyTask>> entry
                in byDay.entries) {
              content
                ..add(
                  pw.Container(
                    width: double.infinity,
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: const pw.BoxDecoration(
                      color: PdfColors.lightBlue50,
                      border: pw.Border(
                        left: pw.BorderSide(
                          color: PdfColors.blue700,
                          width: 3,
                        ),
                      ),
                    ),
                    child: pw.Text(
                      _plannerDateLabel(entry.key),
                      style: pw.TextStyle(
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.blueGrey900,
                      ),
                    ),
                  ),
                )
                ..add(pw.SizedBox(height: 5))
                ..add(_plannerTable(entry.value))
                ..add(pw.SizedBox(height: 13));
            }
          }

          content.add(
            pw.Align(
              alignment: pw.Alignment.center,
              child: pw.Text(
                'Generated from your saved DarsNexa Study Planner entries.',
                style: const pw.TextStyle(
                  fontSize: 8,
                  color: PdfColors.grey600,
                ),
              ),
            ),
          );
          return content;
        },
      ),
    );

    final List<int> bytes = await document.save();
    final String safe = title
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_')
        .toLowerCase();
    final String filename = 'darsnexa_$safe.pdf';
    await shareBytes(bytes, filename, 'application/pdf');
    return filename;
  }

  pw.Widget _plannerSummary(String label, String value) => pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          decoration: pw.BoxDecoration(
            color: PdfColors.grey100,
            borderRadius: pw.BorderRadius.circular(7),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              pw.Text(label,
                  style: const pw.TextStyle(
                      fontSize: 6.5, color: PdfColors.grey700)),
              pw.SizedBox(height: 3),
              pw.Text(value,
                  style: pw.TextStyle(
                      fontSize: 13, fontWeight: pw.FontWeight.bold)),
            ],
          ),
        ),
      );

  pw.Widget _plannerTable(List<StudyTask> tasks) {
    pw.Widget cell(String value,
        {PdfColor background = PdfColors.white, bool bold = false}) {
      return pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        decoration: pw.BoxDecoration(
          color: background,
          border: const pw.Border(
            bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
          ),
        ),
        child: pw.Text(
          value.isEmpty ? '—' : value,
          style: pw.TextStyle(
            fontSize: 8,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: PdfColors.grey900,
          ),
        ),
      );
    }

    final List<pw.TableRow> rows = <pw.TableRow>[
      pw.TableRow(
        children: <pw.Widget>[
          cell('TIME', background: PdfColors.blueGrey100, bold: true),
          cell('SUBJECT', background: PdfColors.blueGrey100, bold: true),
          cell('TOPIC', background: PdfColors.blueGrey100, bold: true),
          cell('STATUS / NOTES', background: PdfColors.blueGrey100, bold: true),
        ],
      ),
      for (final StudyTask task in tasks)
        pw.TableRow(
          verticalAlignment: pw.TableCellVerticalAlignment.middle,
          children: <pw.Widget>[
            cell(
              task.startMinute == null
                  ? 'Not set'
                  : '${formatMinuteOfDay(task.startMinute)}'
                      '${task.endMinute == null ? '' : ' – ${formatMinuteOfDay(task.endMinute)}'}',
              background: PdfColors.grey50,
            ),
            cell(
              task.isBreak ? task.title : task.displaySubject,
              bold: true,
            ),
            cell(task.topic ?? ''),
            cell(
              <String>[
                if (!task.isBreak) task.status.label,
                if (!task.isBreak) 'Priority: ${task.priority.label}',
                if ((task.notes ?? '').trim().isNotEmpty) task.notes!.trim(),
              ].join(' • '),
            ),
          ],
        ),
    ];

    return pw.Table(
      columnWidths: <int, pw.TableColumnWidth>{
        0: const pw.FlexColumnWidth(1.35),
        1: const pw.FlexColumnWidth(1.35),
        2: const pw.FlexColumnWidth(1.65),
        3: const pw.FlexColumnWidth(1.65),
      },
      children: rows,
    );
  }

  String _plannerDateLabel(String key) {
    final DateTime date = parseDayKey(key);
    const List<String> weekdays = <String>[
      'Monday', 'Tuesday', 'Wednesday', 'Thursday',
      'Friday', 'Saturday', 'Sunday',
    ];
    const List<String> months = <String>[
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    return '${weekdays[date.weekday - 1]}, ${date.day} '
        '${months[date.month - 1]} ${date.year}';
  }

  // ── PDF ─────────────────────────────────────────────────────────────────────

  Future<Uint8List> _pdf(String title, List<List<String>> rows) async {
    final pw.Document doc = pw.Document();
    final List<String> headers = rows.first;
    final List<List<String>> data = rows.skip(1).toList();
    doc.addPage(
      pw.MultiPage(
        build: (pw.Context ctx) => <pw.Widget>[
          pw.Header(level: 0, text: title),
          pw.SizedBox(height: 8),
          if (data.isEmpty)
            pw.Text('No sessions in this range.')
          else
            pw.TableHelper.fromTextArray(
              headers: headers,
              data: data,
              headerStyle:
                  const pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
              cellStyle: const pw.TextStyle(fontSize: 8),
              cellAlignment: pw.Alignment.centerLeft,
              headerDecoration:
                  const pw.BoxDecoration(color: PdfColors.grey300),
            ),
          pw.SizedBox(height: 12),
          pw.Text('Generated by DarsNexa Study Hub',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey)),
        ],
      ),
    );
    return doc.save();
  }

  // ── XLSX (hand-built OOXML via archive; avoids a conflicting excel dep) ──────

  Uint8List _xlsx(List<List<String>> rows) {
    final StringBuffer sheet = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<worksheet xmlns="http://schemas.openxmlformats.org/'
          'spreadsheetml/2006/main"><sheetData>');
    for (int r = 0; r < rows.length; r++) {
      sheet.write('<row r="${r + 1}">');
      for (int c = 0; c < rows[r].length; c++) {
        sheet.write('<c r="${_colName(c)}${r + 1}" t="inlineStr">'
            '<is><t xml:space="preserve">${_xml(rows[r][c])}</t></is></c>');
      }
      sheet.write('</row>');
    }
    sheet.write('</sheetData></worksheet>');

    final Archive archive = Archive()
      ..addFile(ArchiveFile.string('[Content_Types].xml', _contentTypes))
      ..addFile(ArchiveFile.string('_rels/.rels', _rootRels))
      ..addFile(ArchiveFile.string('xl/workbook.xml', _workbook))
      ..addFile(ArchiveFile.string('xl/_rels/workbook.xml.rels', _workbookRels))
      ..addFile(ArchiveFile.string('xl/worksheets/sheet1.xml', sheet.toString()));
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static String _colName(int index) {
    String name = '';
    int n = index;
    while (true) {
      name = String.fromCharCode(65 + (n % 26)) + name;
      n = n ~/ 26 - 1;
      if (n < 0) break;
    }
    return name;
  }

  static String _xml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static const String _contentTypes =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '</Types>';

  static const String _rootRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';

  static const String _workbook =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets><sheet name="Study Planner" sheetId="1" r:id="rId1"/></sheets></workbook>';

  static const String _workbookRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
      '</Relationships>';
}
