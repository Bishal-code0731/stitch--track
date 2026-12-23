import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

/// Turns an on-screen document (invoice, receipt, label) into a PDF and prints/shares it.
///
/// The widget is rasterised rather than re-laid-out with `pdf` widgets because the `pdf`
/// package can't shape Devanagari conjuncts — rasterising keeps Nepali text exact.
class DocumentExportService {
  const DocumentExportService();

  /// Renders the [RepaintBoundary] behind [boundaryKey] to PNG bytes.
  Future<Uint8List> capturePng(
    RenderRepaintBoundary boundary, {
    double pixelRatio = 3,
  }) async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  /// Wraps a PNG in a single-page PDF [pageWidthMm] wide, height following the image aspect.
  Future<Uint8List> pdfFromPng(
    Uint8List png, {
    required int widthPx,
    required int heightPx,
    double pageWidthMm = 148,
    int copies = 1,
    @visibleForTesting bool compress = true,
  }) => pdfFromPngs(
    [(png: png, widthPx: widthPx, heightPx: heightPx)],
    pageWidthMm: pageWidthMm,
    copies: copies,
    compress: compress,
  );

  /// One page per image × [copies] (labels: each garment's label repeated).
  Future<Uint8List> pdfFromPngs(
    List<({Uint8List png, int widthPx, int heightPx})> images, {
    double pageWidthMm = 148,
    int copies = 1,
    @visibleForTesting bool compress = true,
  }) async {
    final doc = pw.Document(compress: compress);
    final width = pageWidthMm * PdfPageFormat.mm;
    for (final img in images) {
      final height = width * img.heightPx / img.widthPx;
      final image = pw.MemoryImage(img.png);
      for (var i = 0; i < copies; i++) {
        doc.addPage(
          pw.Page(
            pageFormat: PdfPageFormat(width, height),
            margin: pw.EdgeInsets.zero,
            build: (_) => pw.Image(image, fit: pw.BoxFit.contain),
          ),
        );
      }
    }
    return doc.save();
  }

  /// Opens the platform print dialog.
  Future<void> printPdf(Uint8List pdf, String name) =>
      Printing.layoutPdf(name: name, onLayout: (_) async => pdf);

  /// Saves/downloads the PDF (share sheet on mobile, download on web).
  Future<void> savePdf(Uint8List pdf, String filename) =>
      Printing.sharePdf(bytes: pdf, filename: filename);

  /// Native share sheet with the PDF attached (WhatsApp is picked from the sheet).
  Future<void> sharePdf(Uint8List pdf, String filename, {String? text}) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: text,
          files: [
            XFile.fromData(pdf, mimeType: 'application/pdf', name: filename),
          ],
          fileNameOverrides: [filename],
        ),
      );
    } catch (_) {
      // Web without the Web Share API: fall back to a download.
      await savePdf(pdf, filename);
    }
  }
}

final documentExportServiceProvider = Provider<DocumentExportService>(
  (ref) => const DocumentExportService(),
);
