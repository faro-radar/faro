import 'dart:convert';
import 'dart:typed_data';

/// A small, valid, two-page A4 invoice: no personal document in the repository.
Uint8List sampleInvoicePdf() {
  String stream(String text) => '<< /Length ${text.length} >>\nstream\n$text\nendstream';
  String page(int content) => '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
      '/Resources << /Font << /F1 7 0 R >> >> /Contents $content 0 R >>';
  final objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>',
    page(5),
    page(6),
    stream('BT /F1 28 Tf 72 740 Td (FATTURA 2026/118) Tj ET\n0 0 0 rg 72 600 200 40 re f'),
    stream('BT /F1 20 Tf 72 740 Td (Condizioni di garanzia) Tj ET'),
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  final out = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (final (index, object) in objects.indexed) {
    offsets.add(out.length);
    out.write('${index + 1} 0 obj\n$object\nendobj\n');
  }
  final xref = out.length;
  out.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final offset in offsets) {
    out.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  out.write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return latin1.encode(out.toString());
}
