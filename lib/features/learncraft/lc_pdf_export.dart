import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'lc_controller.dart';
import 'lc_markup.dart';
import 'lc_models.dart';
import 'lc_table.dart';
import 'lc_plugins.dart';
import 'lc_store.dart';
import 'lc_text.dart';

final _arabic = RegExp(r'[؀-ۿݐ-ݿﭐ-﷿ﹰ-﻿]');

/// Renders a widget off screen to PNG bytes (used for equations).
Future<Uint8List?> lcRenderWidget(Widget widget, {double pixelRatio = 3}) async {
  try {
    final view = ui.PlatformDispatcher.instance.implicitView ?? ui.PlatformDispatcher.instance.views.first;
    final key = GlobalKey();
    final root = RenderPositionedBox(alignment: Alignment.topLeft);
    final renderView = RenderView(
      view: view,
      child: root,
      configuration: ViewConfiguration(logicalConstraints: BoxConstraints.tight(const Size(2400, 1400)), devicePixelRatio: 1),
    );
    final pipeline = PipelineOwner()..rootNode = renderView;
    renderView.prepareInitialFrame();
    final build = BuildOwner(focusManager: FocusManager());
    final element = RenderObjectToWidgetAdapter<RenderBox>(
      container: root,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(key: key, child: widget),
        ),
      ),
    ).attachToRenderTree(build);
    build
      ..buildScope(element)
      ..finalizeTree();
    pipeline
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();
    final boundary = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null || boundary.size.isEmpty) return null;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}

Future<Uint8List?> _mathPng(String tex, {required bool display, double size = 15}) => lcRenderWidget(
  Math.tex(
    tex,
    mathStyle: display ? MathStyle.display : MathStyle.text,
    textStyle: TextStyle(fontSize: size * 1.25, color: const Color(0xFF1E2B33)),
    onErrorFallback: (e) => Text('\$$tex\$', style: const TextStyle(color: Color(0xFFB00020))),
  ),
);

/// The notebook as a PDF: cover, contents, then every page in module order
/// with headings, outlines, code, equations, images, callouts and CER.
Future<Uint8List> lcNotebookPdf(LcController lc, LcTrack track, {required LcText t}) async {
  final w = lc.workspace;
  final arabicFont = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoNaskhArabic.ttf'));
  final latinFont = pw.Font.ttf(await rootBundle.load('assets/fonts/Inter.ttf'));
  final mono = pw.Font.courier();
  final rtlBook = track.lang == 'ar';
  const ink = PdfColor.fromInt(0xFF1E2B33);
  const mute = PdfColor.fromInt(0xFF66737C);
  const line = PdfColor.fromInt(0xFFE3E7EB);
  const field = PdfColor.fromInt(0xFFF3F5F7);
  const accent = PdfColor.fromInt(0xFF3366E6);
  final theme = pw.ThemeData.withFont(base: rtlBook ? arabicFont : latinFont, bold: rtlBook ? arabicFont : latinFont, fontFallback: [rtlBook ? latinFont : arabicFont]);

  // Pages in module order, then pages without a module.
  final modules = w.lcModulesOf(track.id);
  final groups = <(LcModule?, List<LcPage>)>[
    for (final m in modules) (m, w.lcPagesOf(track.id, module: m.id)),
    (null, w.lcPagesOf(track.id).where((p) => p.module == null || modules.every((m) => m.id != p.module)).toList()),
  ].where((g) => g.$2.isNotEmpty).toList();

  pw.TextStyle styleFor(String s, pw.TextStyle base) =>
      _arabic.hasMatch(s) ? base.copyWith(font: arabicFont, fontBold: arabicFont, fontFallback: [latinFont]) : base.copyWith(font: latinFont, fontBold: latinFont, fontFallback: [arabicFont]);

  final mathCache = <String, Uint8List?>{};
  Future<pw.Widget> rich(String text, pw.TextStyle base, {required bool rtl}) async {
    final spans = <pw.InlineSpan>[];
    for (final tok in lcTokens(text)) {
      switch (tok.kind) {
        case LcTok.math:
          final png = mathCache[tok.text] ??= await _mathPng(tok.text, display: false, size: base.fontSize ?? 11);
          if (png != null) {
            final img = pw.MemoryImage(png);
            spans.add(pw.WidgetSpan(child: pw.Image(img, height: (base.fontSize ?? 11) * 1.5), baseline: -2));
          } else {
            spans.add(pw.TextSpan(text: tok.text, style: styleFor(tok.text, base)));
          }
        case LcTok.bold:
          spans.add(
            pw.TextSpan(
              text: lcPlain(tok.text),
              style: styleFor(tok.text, base.copyWith(fontWeight: pw.FontWeight.bold)),
            ),
          );
        case LcTok.italic:
          spans.add(
            pw.TextSpan(
              text: lcPlain(tok.text),
              style: styleFor(tok.text, base.copyWith(fontStyle: pw.FontStyle.italic)),
            ),
          );
        case LcTok.code:
          spans.add(
            pw.TextSpan(
              text: ' ${tok.text} ',
              style: base.copyWith(
                font: mono,
                background: const pw.BoxDecoration(color: field),
              ),
            ),
          );
        case LcTok.link:
          spans.add(
            pw.TextSpan(
              text: tok.text,
              style: styleFor(tok.text, base.copyWith(color: accent, fontWeight: pw.FontWeight.bold)),
            ),
          );
        case LcTok.tag:
          spans.add(
            pw.TextSpan(
              text: '#${tok.text}',
              style: styleFor(tok.text, base.copyWith(color: mute)),
            ),
          );
        case LcTok.mark:
          spans.add(
            pw.TextSpan(
              text: tok.text,
              style: styleFor(tok.text, base.copyWith(background: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFFFF1A8)))),
            ),
          );
        case LcTok.cloze:
          spans.add(
            pw.TextSpan(
              text: tok.text,
              style: styleFor(tok.text, base.copyWith(decoration: pw.TextDecoration.underline)),
            ),
          );
        case LcTok.url:
          spans.add(
            pw.TextSpan(
              text: tok.text,
              style: base.copyWith(color: accent, font: latinFont),
            ),
          );
        case LcTok.strike:
          spans.add(
            pw.TextSpan(
              text: lcPlain(tok.text),
              style: styleFor(tok.text, base.copyWith(decoration: pw.TextDecoration.lineThrough, color: mute)),
            ),
          );
        case LcTok.underline:
          spans.add(
            pw.TextSpan(
              text: lcPlain(tok.text),
              style: styleFor(tok.text, base.copyWith(decoration: pw.TextDecoration.underline)),
            ),
          );
        case LcTok.weblink:
          spans.add(
            pw.TextSpan(
              text: tok.text,
              style: styleFor(tok.text, base.copyWith(color: accent, decoration: pw.TextDecoration.underline)),
            ),
          );
        case LcTok.text:
          spans.add(pw.TextSpan(text: tok.text, style: styleFor(tok.text, base)));
      }
    }
    return pw.Directionality(
      textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      child: pw.RichText(
        text: pw.TextSpan(children: spans, style: base),
        textAlign: rtl ? pw.TextAlign.right : pw.TextAlign.left,
      ),
    );
  }

  pw.Widget plain(String s, pw.TextStyle style, {bool? rtl}) => pw.Text(
    s,
    style: styleFor(s, style),
    textDirection: (rtl ?? _arabic.hasMatch(s)) ? pw.TextDirection.rtl : pw.TextDirection.ltr,
    textAlign: (rtl ?? rtlBook) ? pw.TextAlign.right : pw.TextAlign.left,
  );

  final body = <pw.Widget>[];
  for (final (module, pages) in groups) {
    body.add(
      pw.Header(
        level: 0,
        decoration: const pw.BoxDecoration(),
        child: plain(module?.name ?? t('Other pages'), const pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: accent)),
      ),
    );
    if (module != null && module.summary.isNotEmpty) {
      body.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 10),
          child: plain(module.summary, const pw.TextStyle(fontSize: 10.5, color: mute)),
        ),
      );
    }
    for (final page in pages) {
      final rtl = page.rtl;
      final doc = await lc.doc(page.id);
      body.add(pw.SizedBox(height: 8));
      body.add(
        plain(
          page.title,
          const pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: ink),
          rtl: rtl,
        ),
      );
      if (page.tags.isNotEmpty) {
        body.add(plain(page.tags.map((x) => '#$x').join('  '), const pw.TextStyle(fontSize: 9, color: mute), rtl: rtl));
      }
      body.add(pw.SizedBox(height: 6));
      final counts = <int, int>{};
      for (final b in doc.blocks) {
        if (b.numbered) {
          counts[b.indent] = (counts[b.indent] ?? 0) + 1;
          counts.removeWhere((k, _) => k > b.indent);
        } else {
          counts.removeWhere((k, _) => k >= b.indent);
        }
        final pad = pw.EdgeInsets.only(left: rtl ? 0 : b.indent * 14.0, right: rtl ? b.indent * 14.0 : 0, bottom: 4);
        switch (b.type) {
          case LcBlockType.text:
            if (b.text.trim().isEmpty) {
              body.add(pw.SizedBox(height: 6));
              continue;
            }
            body.add(
              pw.Padding(
                padding: pad,
                child: pw.Directionality(
                  textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      if (b.numbered)
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(left: 1, right: 5),
                          child: pw.Text('${counts[b.indent]}.', style: const pw.TextStyle(fontSize: 11, color: mute)),
                        )
                      else if (b.bullet)
                        pw.Container(
                          width: 4,
                          height: 4,
                          margin: const pw.EdgeInsets.only(top: 5, left: 3, right: 6),
                          decoration: const pw.BoxDecoration(color: mute, shape: pw.BoxShape.circle),
                        ),
                      pw.Expanded(
                        child: await rich(b.text, const pw.TextStyle(fontSize: 11, color: ink, lineSpacing: 2), rtl: rtl),
                      ),
                    ],
                  ),
                ),
              ),
            );
          case LcBlockType.heading:
            body.add(
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 6, bottom: 4),
                child: await rich(
                  b.text,
                  pw.TextStyle(fontSize: b.level == 1 ? 15 : (b.level == 2 ? 13.5 : 12), fontWeight: pw.FontWeight.bold, color: ink),
                  rtl: rtl,
                ),
              ),
            );
          case LcBlockType.table:
            final table = LcTable.parse(b.text);
            pw.Alignment al(String a) => a == 'c' ? pw.Alignment.center : (a == 'r' ? pw.Alignment.centerRight : pw.Alignment.centerLeft);
            final widths = (b.fields['w'] ?? '').split(',').map((s) => double.tryParse(s)).toList();
            body.add(
              pw.Padding(
                padding: pad,
                child: pw.Table(
                  border: pw.TableBorder.all(color: line, width: .6),
                  columnWidths: {
                    if (widths.length == table.columns && widths.every((w) => w != null))
                      for (var c = 0; c < table.columns; c++) c: pw.FlexColumnWidth(widths[c]!),
                  },
                  children: [
                    for (final (r, row) in [table.header, ...table.rows].indexed)
                      pw.TableRow(
                        decoration: r == 0 ? const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF1F1F4)) : null,
                        children: [
                          for (var c = 0; c < table.columns; c++)
                            pw.Container(
                              padding: const pw.EdgeInsets.all(4),
                              alignment: al(table.align[c]),
                              child: await rich(
                                row[c],
                                pw.TextStyle(fontSize: 10, color: ink, fontWeight: r == 0 ? pw.FontWeight.bold : null),
                                rtl: rtl,
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            );
          case LcBlockType.divider:
            body.add(
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 6),
                child: pw.Divider(color: line, thickness: .8),
              ),
            );
          case LcBlockType.quote:
            body.add(
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                margin: pad,
                decoration: pw.BoxDecoration(
                  border: pw.Border(
                    left: rtl ? pw.BorderSide.none : const pw.BorderSide(color: line, width: 3),
                    right: rtl ? const pw.BorderSide(color: line, width: 3) : pw.BorderSide.none,
                  ),
                ),
                child: await rich(b.text, const pw.TextStyle(fontSize: 11, color: mute), rtl: rtl),
              ),
            );
          case LcBlockType.callout:
            body.add(
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                margin: pad,
                decoration: pw.BoxDecoration(color: field, borderRadius: pw.BorderRadius.circular(6)),
                child: pw.Column(
                  crossAxisAlignment: rtl ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
                  children: [
                    plain(
                      t(switch (b.style) {
                        'definition' => 'Definition',
                        'example' => 'Example',
                        'warning' => 'Warning',
                        'question' => 'Question',
                        _ => 'Note',
                      }),
                      const pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: accent),
                      rtl: rtl,
                    ),
                    pw.SizedBox(height: 2),
                    await rich(b.text, const pw.TextStyle(fontSize: 11, color: ink), rtl: rtl),
                  ],
                ),
              ),
            );
          case LcBlockType.code:
            body.add(
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(8),
                margin: const pw.EdgeInsets.only(bottom: 6),
                decoration: pw.BoxDecoration(color: field, borderRadius: pw.BorderRadius.circular(6)),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    if (b.style.isNotEmpty && b.style != 'plaintext') pw.Text(b.style, style: const pw.TextStyle(fontSize: 8, color: mute)),
                    pw.Text(
                      b.text,
                      style: pw.TextStyle(font: mono, fontSize: 9, color: ink),
                    ),
                  ],
                ),
              ),
            );
          case LcBlockType.math:
            final png = await _mathPng(b.text, display: true, size: 13);
            body.add(
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 6),
                child: pw.Center(
                  child: png == null ? pw.Text(b.text, style: pw.TextStyle(font: mono, fontSize: 10)) : pw.Image(pw.MemoryImage(png), height: 28),
                ),
              ),
            );
          case LcBlockType.image:
            final bytes = b.file == null ? null : await lc.imageBytes(b.file!);
            if (bytes != null) {
              try {
                final frac = (double.tryParse(b.fields['w'] ?? '') ?? 1).clamp(.15, 1.0);
                final align = switch (b.fields['align']) {
                  'center' => pw.CrossAxisAlignment.center,
                  'end' => rtl ? pw.CrossAxisAlignment.start : pw.CrossAxisAlignment.end,
                  _ => rtl ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
                };
                body.add(
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(vertical: 6),
                    child: pw.Column(
                      crossAxisAlignment: align,
                      children: [
                        pw.ConstrainedBox(
                          constraints: pw.BoxConstraints(maxHeight: 300 * frac + 60, maxWidth: 480 * frac),
                          child: pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.contain),
                        ),
                        if (b.caption.isNotEmpty) plain(b.caption, const pw.TextStyle(fontSize: 9, color: mute)),
                      ],
                    ),
                  ),
                );
              } catch (_) {}
            }
          case LcBlockType.file:
            if (b.file != null) {
              body.add(
                pw.Padding(
                  padding: pad,
                  child: plain('${t('File')}: ${b.file!.name}', const pw.TextStyle(fontSize: 10, color: mute)),
                ),
              );
            }
          case LcBlockType.cer:
            final rows = <pw.Widget>[];
            for (final (key, label) in [('claim', t('Claim')), ('evidence', t('Evidence')), ('reasoning', t('Reasoning'))]) {
              rows.add(
                plain(
                  label,
                  const pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: accent),
                  rtl: rtl,
                ),
              );
              rows.add(await rich(b.fields[key] ?? '', const pw.TextStyle(fontSize: 10.5, color: ink), rtl: rtl));
              rows.add(pw.SizedBox(height: 4));
            }
            body.add(
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                margin: pad,
                decoration: pw.BoxDecoration(color: field, borderRadius: pw.BorderRadius.circular(6)),
                child: pw.Column(crossAxisAlignment: rtl ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start, children: rows),
              ),
            );
          case LcBlockType.plugin:
            final plugin = lcPluginById(b.style, lc.workspace);
            body.add(
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                margin: pad,
                decoration: pw.BoxDecoration(color: field, borderRadius: pw.BorderRadius.circular(6)),
                child: pw.Column(
                  crossAxisAlignment: rtl ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
                  children: [
                    plain(
                      plugin?.name ?? b.style,
                      const pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: accent),
                      rtl: rtl,
                    ),
                    plain(lcPluginPlain(b, lc.workspace), const pw.TextStyle(fontSize: 10, color: ink), rtl: rtl),
                  ],
                ),
              ),
            );
          case LcBlockType.feynman:
            body.add(
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                margin: pad,
                decoration: pw.BoxDecoration(color: field, borderRadius: pw.BorderRadius.circular(6)),
                child: pw.Column(
                  crossAxisAlignment: rtl ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
                  children: [
                    plain(
                      '${t('Explain it simply (Feynman)')}: ${b.fields['topic'] ?? ''}',
                      const pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: accent),
                      rtl: rtl,
                    ),
                    await rich(b.fields['explain'] ?? b.text, const pw.TextStyle(fontSize: 10.5, color: ink), rtl: rtl),
                  ],
                ),
              ),
            );
        }
      }
      if (doc.highlights.any((h) => h.note.isNotEmpty)) {
        body.add(pw.SizedBox(height: 4));
        for (final h in doc.highlights.where((h) => h.note.isNotEmpty)) {
          body.add(plain('“${h.text}” — ${h.note}', const pw.TextStyle(fontSize: 9.5, color: mute), rtl: rtl));
        }
      }
      body.add(pw.Divider(color: line, thickness: .5));
    }
  }

  final pdf = pw.Document(title: track.name, author: 'LearnCraft', theme: theme);
  final dir = rtlBook ? pw.TextDirection.rtl : pw.TextDirection.ltr;
  pdf.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      textDirection: dir,
      build: (_) => pw.Column(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        crossAxisAlignment: rtlBook ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
        children: [
          plain(t('LearnCraft space'), const pw.TextStyle(fontSize: 12, color: mute)),
          pw.SizedBox(height: 8),
          plain(track.name, const pw.TextStyle(fontSize: 30, fontWeight: pw.FontWeight.bold, color: ink)),
          if (track.provider.isNotEmpty) plain(track.provider, const pw.TextStyle(fontSize: 14, color: mute)),
          if (track.about.isNotEmpty) ...[pw.SizedBox(height: 14), plain(track.about, const pw.TextStyle(fontSize: 12, color: ink))],
          pw.SizedBox(height: 24),
          plain(
            t('{p} pages · {c} cards · exported {d}', {'p': groups.fold<int>(0, (a, g) => a + g.$2.length), 'c': w.lcCardsOf(track: track.id).length, 'd': t.date(DateTime.now())}),
            const pw.TextStyle(fontSize: 11, color: mute),
          ),
          pw.SizedBox(height: 30),
          plain(t('Contents'), const pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: ink)),
          pw.SizedBox(height: 6),
          for (final (module, pages) in groups) ...[
            plain(module?.name ?? t('Other pages'), const pw.TextStyle(fontSize: 11.5, fontWeight: pw.FontWeight.bold, color: accent)),
            for (final p in pages) plain('   ${p.title}', const pw.TextStyle(fontSize: 10.5, color: ink)),
            pw.SizedBox(height: 4),
          ],
        ],
      ),
    ),
  );
  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      textDirection: dir,
      margin: const pw.EdgeInsets.fromLTRB(40, 40, 40, 40),
      footer: (c) => pw.Align(
        alignment: pw.Alignment.center,
        child: pw.Text('${track.name}  ·  ${c.pageNumber} / ${c.pagesCount}', style: styleFor(track.name, const pw.TextStyle(fontSize: 8, color: mute))),
      ),
      build: (_) => body,
    ),
  );
  return pdf.save();
}
