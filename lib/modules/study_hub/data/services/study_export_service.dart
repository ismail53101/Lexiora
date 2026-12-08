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


  /// Exports exactly one printable A4 page for the selected planner period.
  /// Every study subject has an empty pen-and-paper checkbox immediately
  /// before its name. App status values are intentionally not printed.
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

    final ByteData fontData =
        await rootBundle.load('assets/fonts/NotoNaskhArabic.ttf');
    final pw.Font plannerFont = pw.Font.ttf(fontData);
    final DateTime firstDate = parseDayKey(startDay);
    final bool landscape = period != PlannerExportPeriod.daily;
    final pw.Document document = pw.Document(
      title: title,
      author: 'DarsNexa',
      subject: 'Study Planner',
    );

    document.addPage(
      pw.Page(
        pageFormat: landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
        margin: pw.EdgeInsets.fromLTRB(
          landscape ? 18 : 26,
          landscape ? 16 : 22,
          landscape ? 18 : 26,
          landscape ? 16 : 22,
        ),
        theme: pw.ThemeData.withFont(base: plannerFont, bold: plannerFont),
        build: (pw.Context context) {
          if (period == PlannerExportPeriod.daily) {
            return _dailyPlannerPage(title, firstDate, ordered);
          }
          if (period == PlannerExportPeriod.weekly) {
            return _weeklyPlannerPage(title, firstDate, byDay);
          }
          return _monthlyPlannerPage(
            title,
            DateTime(firstDate.year, firstDate.month),
            byDay,
          );
        },
      ),
    );

    final List<int> bytes = await document.save();
    final String safe = title
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_')
        .toLowerCase();
    final String filename = 'darsnexa_' + safe + '.pdf';
    await shareBytes(bytes, filename, 'application/pdf');
    return filename;
  }

  pw.Widget _dailyPlannerPage(
    String title,
    DateTime date,
    List<StudyTask> tasks,
  ) {
    final List<StudyTask> sessions =
        tasks.where((StudyTask task) => !task.isBreak).toList();
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: <pw.Widget>[
        _plannerHeader(title, _plannerDateLabel(dayKey(date))),
        pw.SizedBox(height: 12),
        pw.Expanded(
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: <pw.Widget>[
              pw.Expanded(
                flex: 3,
                child: pw.Column(
                  children: <pw.Widget>[
                    _plannerSectionTitle("TODAY'S FOCUS"),
                    pw.Container(
                      height: 105,
                      width: double.infinity,
                      padding: const pw.EdgeInsets.all(8),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(color: PdfColors.grey500),
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: <pw.Widget>[
                          for (final StudyTask task in sessions.take(3))
                            pw.Padding(
                              padding: const pw.EdgeInsets.only(bottom: 5),
                              child: _plannerSubject(task, 8),
                            ),
                        ],
                      ),
                    ),
                    pw.SizedBox(height: 10),
                    _plannerSectionTitle('NOTES'),
                    pw.Expanded(
                      child: pw.Container(
                        width: double.infinity,
                        padding: const pw.EdgeInsets.all(7),
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: PdfColors.grey500),
                        ),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: <pw.Widget>[
                            for (final StudyTask task in sessions)
                              if ((task.notes ?? '').trim().isNotEmpty)
                                pw.Padding(
                                  padding: const pw.EdgeInsets.only(bottom: 4),
                                  child: pw.Text(
                                    task.displaySubject + ': ' + task.notes!.trim(),
                                    style: const pw.TextStyle(fontSize: 7),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Expanded(
                flex: 5,
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: <pw.Widget>[
                    _plannerSectionTitle('TIME  /  SUBJECT  /  TOPIC'),
                    pw.Expanded(
                      child: pw.FittedBox(
                        fit: pw.BoxFit.scaleDown,
                        alignment: pw.Alignment.topLeft,
                        child: pw.Table(
                        border: pw.TableBorder.all(
                          color: PdfColors.grey500,
                          width: 0.55,
                        ),
                        columnWidths: <int, pw.TableColumnWidth>{
                          0: const pw.FlexColumnWidth(1.25),
                          1: const pw.FlexColumnWidth(2.0),
                        },
                        children: <pw.TableRow>[
                          _plannerTableHeader(<String>['TIME', 'SUBJECT / TOPIC']),
                          if (tasks.isEmpty) _plannerEmptyRow('No sessions scheduled'),
                          for (final StudyTask task in tasks)
                            pw.TableRow(
                              verticalAlignment: pw.TableCellVerticalAlignment.middle,
                              children: <pw.Widget>[
                                _plannerCell(_plannerTime(task), 8),
                                pw.Container(
                                  padding: const pw.EdgeInsets.all(5),
                                  child: task.isBreak
                                      ? pw.Text(
                                          'BREAK  ' + task.title,
                                          style: pw.TextStyle(
                                            fontSize: 8,
                                            fontWeight: pw.FontWeight.bold,
                                          ),
                                        )
                                      : pw.Column(
                                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                                          children: <pw.Widget>[
                                            _plannerSubject(task, 8),
                                            if ((task.topic ?? '').trim().isNotEmpty)
                                              pw.Padding(
                                                padding: const pw.EdgeInsets.only(left: 11, top: 2),
                                                child: pw.Text(
                                                  task.topic!.trim(),
                                                  style: const pw.TextStyle(fontSize: 7),
                                                ),
                                              ),
                                          ],
                                        ),
                                ),
                              ],
                            ),
                        ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 6),
        _plannerFooter(),
      ],
    );
  }

  pw.Widget _weeklyPlannerPage(
    String title,
    DateTime weekStart,
    Map<String, List<StudyTask>> tasksByDay,
  ) {
    final List<pw.Widget> columns = <pw.Widget>[];
    for (int i = 0; i < 7; i++) {
      final DateTime date = weekStart.add(Duration(days: i));
      final List<StudyTask> sessions =
          (tasksByDay[dayKey(date)] ?? const <StudyTask>[])
              .where((StudyTask task) => !task.isBreak)
              .toList();
      columns.add(
        pw.Expanded(
          child: pw.Container(
            height: 468,
            margin: const pw.EdgeInsets.only(right: 3),
            padding: const pw.EdgeInsets.all(3),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey500, width: 0.5),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: <pw.Widget>[
                pw.Container(
                  width: double.infinity,
                  color: PdfColors.blueGrey100,
                  padding: const pw.EdgeInsets.symmetric(vertical: 4),
                  child: pw.Text(
                    _plannerWeekday(date.weekday) + ' ' + date.day.toString(),
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold),
                  ),
                ),
                pw.SizedBox(height: 3),
                pw.Expanded(
                  child: pw.FittedBox(
                    fit: pw.BoxFit.scaleDown,
                    alignment: pw.Alignment.topLeft,
                    child: pw.Container(
                      width: 100,
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: <pw.Widget>[
                          if (sessions.isEmpty)
                            pw.Text('No sessions', style: const pw.TextStyle(fontSize: 6)),
                          for (final StudyTask task in sessions)
                            pw.Padding(
                              padding: const pw.EdgeInsets.only(bottom: 4),
                              child: pw.Column(
                                crossAxisAlignment: pw.CrossAxisAlignment.start,
                                children: <pw.Widget>[
                                  pw.Text(
                                    _plannerTime(task),
                                    style: const pw.TextStyle(fontSize: 6),
                                  ),
                                  _plannerSubject(task, 6.5),
                                  if ((task.topic ?? '').trim().isNotEmpty)
                                    pw.Padding(
                                      padding: const pw.EdgeInsets.only(left: 10),
                                      child: pw.Text(
                                        task.topic!.trim(),
                                        style: const pw.TextStyle(fontSize: 5.5),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                pw.Container(
                  width: double.infinity,
                  padding: const pw.EdgeInsets.only(top: 3),
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(top: pw.BorderSide(color: PdfColors.grey400, width: 0.5)),
                  ),
                  child: pw.Text('Notes: __________', style: const pw.TextStyle(fontSize: 5.5)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: <pw.Widget>[
        _plannerHeader(
          title,
          _plannerDateLabel(dayKey(weekStart)) + ' – ' +
              _plannerDateLabel(dayKey(weekStart.add(const Duration(days: 6)))),
        ),
        pw.SizedBox(height: 8),
        pw.Row(children: columns),
        pw.Spacer(),
        _plannerFooter(),
      ],
    );
  }

  pw.Widget _monthlyPlannerPage(
    String title,
    DateTime month,
    Map<String, List<StudyTask>> tasksByDay,
  ) {
    final int leading = DateTime(month.year, month.month, 1).weekday - 1;
    final DateTime firstCell =
        DateTime(month.year, month.month, 1).subtract(Duration(days: leading));
    final List<pw.Widget> weeks = <pw.Widget>[];

    for (int week = 0; week < 6; week++) {
      final List<pw.Widget> cells = <pw.Widget>[];
      for (int weekday = 0; weekday < 7; weekday++) {
        final DateTime date = firstCell.add(Duration(days: week * 7 + weekday));
        final bool inMonth = date.month == month.month;
        final List<StudyTask> sessions = inMonth
            ? (tasksByDay[dayKey(date)] ?? const <StudyTask>[])
                .where((StudyTask task) => !task.isBreak)
                .toList()
            : const <StudyTask>[];
        cells.add(
          pw.Expanded(
            child: pw.Container(
              height: 66,
              margin: const pw.EdgeInsets.all(1),
              padding: const pw.EdgeInsets.all(2.5),
              decoration: pw.BoxDecoration(
                color: inMonth ? PdfColors.white : PdfColors.grey100,
                border: pw.Border.all(color: PdfColors.grey400, width: 0.45),
              ),
              child: pw.FittedBox(
                fit: pw.BoxFit.scaleDown,
                alignment: pw.Alignment.topLeft,
                child: pw.Container(
                  width: 100,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: <pw.Widget>[
                      pw.Text(
                        inMonth ? date.day.toString() : '',
                        style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
                      ),
                      for (final StudyTask task in sessions)
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(top: 1.5),
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: <pw.Widget>[
                              pw.Text(_plannerTime(task), style: const pw.TextStyle(fontSize: 5)),
                              _plannerSubject(task, 5.5),
                              if ((task.topic ?? '').trim().isNotEmpty)
                                pw.Padding(
                                  padding: const pw.EdgeInsets.only(left: 9),
                                  child: pw.Text(
                                    task.topic!.trim(),
                                    style: const pw.TextStyle(fontSize: 4.8),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }
      weeks.add(pw.Expanded(child: pw.Row(children: cells)));
    }

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: <pw.Widget>[
        _plannerHeader(title, _plannerMonthName(month.month) + ' ' + month.year.toString()),
        pw.SizedBox(height: 6),
        pw.Row(
          children: <pw.Widget>[
            for (final String label in <String>['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'])
              pw.Expanded(
                child: pw.Container(
                  padding: const pw.EdgeInsets.symmetric(vertical: 4),
                  color: PdfColors.blueGrey100,
                  child: pw.Text(
                    label,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold),
                  ),
                ),
              ),
          ],
        ),
        pw.Expanded(child: pw.Column(children: weeks)),
        _plannerFooter(),
      ],
    );
  }

  pw.Widget _plannerHeader(String title, String subtitle) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: <pw.Widget>[
          pw.Text(
            'DARSNEXA  /  STUDY PLANNER',
            style: pw.TextStyle(fontSize: 7, letterSpacing: 1, color: PdfColors.blueGrey700),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            title.toUpperCase(),
            style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(subtitle, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
        ],
      );

  pw.Widget _plannerSectionTitle(String text) => pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 6),
        color: PdfColors.blueGrey100,
        child: pw.Text(text, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
      );

  pw.TableRow _plannerTableHeader(List<String> labels) => pw.TableRow(
        children: <pw.Widget>[
          for (final String label in labels)
            pw.Container(
              padding: const pw.EdgeInsets.all(5),
              color: PdfColors.blueGrey100,
              child: pw.Text(label, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
            ),
        ],
      );

  pw.TableRow _plannerEmptyRow(String message) => pw.TableRow(
        children: <pw.Widget>[
          pw.Container(padding: const pw.EdgeInsets.all(8), child: pw.Text(message, style: const pw.TextStyle(fontSize: 8))),
          pw.Container(),
        ],
      );

  pw.Widget _plannerCell(String text, double fontSize) => pw.Container(
        padding: const pw.EdgeInsets.all(5),
        child: pw.Text(text, style: pw.TextStyle(fontSize: fontSize)),
      );

  /// The empty square is placed directly before the subject label.
  pw.Widget _plannerSubject(StudyTask task, double fontSize) => pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: <pw.Widget>[
          pw.Container(
            width: 7,
            height: 7,
            margin: const pw.EdgeInsets.only(top: 1.5, right: 3),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.black, width: 0.8),
            ),
          ),
          pw.Expanded(
            child: pw.Text(
              task.displaySubject,
              style: pw.TextStyle(fontSize: fontSize, fontWeight: pw.FontWeight.bold),
            ),
          ),
        ],
      );

  String _plannerTime(StudyTask task) {
    if (task.startMinute == null) return 'Time not set';
    final String start = formatMinuteOfDay(task.startMinute);
    final String end = task.endMinute == null
        ? ''
        : ' – ' + formatMinuteOfDay(task.endMinute);
    return start + end;
  }

  String _plannerWeekday(int weekday) =>
      const <String>['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'][weekday - 1];

  String _plannerMonthName(int month) => const <String>[
        'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December',
      ][month - 1];

  pw.Widget _plannerFooter() => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'DarsNexa  •  Tick the box beside each subject when completed',
          style: const pw.TextStyle(fontSize: 6, color: PdfColors.grey600),
        ),
      );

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
    return weekdays[date.weekday - 1] + ', ' + date.day.toString() + ' ' +
        months[date.month - 1] + ' ' + date.year.toString();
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
