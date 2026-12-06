import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Entirely on-device document processing. No network calls, model keys or
/// cloud services are used anywhere in this file.

/// Text pulled from a document plus anything the user should know about what
/// could NOT be read (pictures, empty slides, very long files...).
class ExtractedDocument {
  const ExtractedDocument(this.text, this.notices);
  final String text;
  final List<String> notices;
}

/// Result of question generation. [notice] explains a short or empty result.
class StudySet {
  const StudySet(this.questions, this.notice);
  final List<Map<String, dynamic>> questions;
  final String? notice;
}

class DocumentStudyException implements Exception {
  const DocumentStudyException(this.message);
  final String message;
  @override
  String toString() => message;
}

class DocumentStudyService {
  DocumentStudyService._();

  static const int maxInputBytes = 25 * 1024 * 1024;
  static const int maxPptxBytes = 60 * 1024 * 1024; // decks are mostly pictures
  static const int maxTextChars = 400000;

  static const Set<String> _plainExts = {'txt', 'md', 'csv', 'html', 'htm', 'log'};

  static String _ext(String path) {
    final i = path.lastIndexOf('.');
    return i < 0 ? '' : path.substring(i + 1).toLowerCase();
  }

  /// Kept for existing callers; prefer [extractDocument] so notices are not lost.
  static Future<String> extractText(String path) async =>
      (await extractDocument(path)).text;

  static Future<ExtractedDocument> extractDocument(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      throw const DocumentStudyException('The source file is no longer available.');
    }
    final size = await file.length();
    if (size == 0) throw const DocumentStudyException('This file is empty.');
    final ext = _ext(path);
    final limit = ext == 'pptx' ? maxPptxBytes : maxInputBytes;
    if (size > limit) {
      throw DocumentStudyException(
          'This file is larger than ${limit ~/ (1024 * 1024)} MB. Choose a smaller document.');
    }

    Map<String, Object> raw;
    if (ext == 'pdf') {
      raw = await compute(_extractPdf, path);
    } else if (ext == 'docx') {
      raw = await compute(_extractDocx, path);
    } else if (ext == 'pptx') {
      raw = await compute(_extractPptx, path);
    } else if (ext == 'ppt') {
      throw const DocumentStudyException(
          'Old PowerPoint (.ppt) files are not supported. Open the file in PowerPoint, choose Save As ▸ PowerPoint Presentation (.pptx), then import that file.');
    } else if (ext == 'doc') {
      throw const DocumentStudyException(
          'Old Word (.doc) files are not supported. Save the file as .docx and import that instead.');
    } else if (_plainExts.contains(ext)) {
      raw = await compute(_extractPlain, path);
    } else {
      throw const DocumentStudyException(
          'Supported formats: PDF, DOCX, PPTX, TXT, Markdown, CSV, HTML and LOG.');
    }

    final notices = List<String>.from(raw['notices'] as List);
    var text = _clean('${raw['text']}', reflow: ext == 'pdf' || _plainExts.contains(ext));
    if (ext == 'pdf' || _plainExts.contains(ext)) text = _markHeadings(text);
    final minChars = ext == 'pptx' ? 30 : 80;
    if (text.trim().length < minChars) {
      throw DocumentStudyException(ext == 'pptx'
          ? 'No readable text was found in this presentation. Slides that contain only pictures need OCR, which is not available offline.'
          : 'Not enough readable text was found. Scanned PDFs need OCR, which is not enabled in this offline build.');
    }
    text = _truncate(text, notices);
    return ExtractedDocument(text, notices);
  }

  /// Summary built only from sentences that exist in the document, so no
  /// letters or words can be lost. Long documents are processed in chunks.
  static Future<String> summarize(String text, {int? maxSentences}) =>
      compute(_summarizeText, _SummaryInput(text, maxSentences));

  /// Builds flashcard/quiz material from the document itself. Returns fewer
  /// questions (and a [StudySet.notice]) rather than inventing weak ones.
  static Future<StudySet> generateStudySet(
    String text, {
    int count = 10,
    String difficulty = 'Medium',
    int? seed,
  }) async {
    final raw = await compute(_buildStudySet, _QuestionInput(text, count, difficulty, seed));
    return StudySet(
      (raw['questions'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList(),
      raw['notice'] as String?,
    );
  }

  static Future<List<Map<String, dynamic>>> generateQuestions(
    String text, {int count = 10, String difficulty = 'Medium'}) async =>
      (await generateStudySet(text, count: count, difficulty: difficulty)).questions;

  /// Comparison key used to detect duplicate cards/questions.
  static String normalizeForCompare(String s) => _norm(s);

  /// Meaningful word stems, used to grade typed answers.
  static Set<String> contentStems(String s) => _contentStems(s);

  static String _truncate(String text, List<String> notices) {
    if (text.length <= maxTextChars) return text;
    var cut = text.lastIndexOf('\n', maxTextChars);
    if (cut < maxTextChars ~/ 2) cut = maxTextChars;
    final u = text.codeUnitAt(cut - 1);
    if (u >= 0xD800 && u <= 0xDBFF) cut--; // never split a surrogate pair
    notices.add(
        'This document is very long, so only the first ${(cut / 1000).round()}k characters were used.');
    return text.substring(0, cut);
  }
}

// ───────────────────────── Text cleaning ─────────────────────────

final RegExp _bulletRe = RegExp(r'^\s*(?:[•▪◦●\-–*]|\d{1,2}[.)])\s+');

String _clean(String input, {bool reflow = false}) {
  var s = input
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F]'), ' ')
      .replaceAll('\u00AD', '')
      .replaceAll(RegExp('[\u200B\u200C\u200D\uFEFF]'), '')
      .replaceAll(RegExp('[\u00A0\u2007\u202F]'), ' ')
      .replaceAll('\uFB00', 'ff')
      .replaceAll('\uFB01', 'fi')
      .replaceAll('\uFB02', 'fl')
      .replaceAll('\uFB03', 'ffi')
      .replaceAll('\uFB04', 'ffl')
      .replaceAll('\uFFFD', '');
  s = s.replaceAll(RegExp(r'[ \t]+'), ' ');
  if (reflow) {
    // Join words hyphenated across a line break, then rejoin wrapped lines.
    s = s.replaceAllMapped(
        RegExp(r'(\p{L})-\n(\p{Ll})', unicode: true), (m) => '${m[1]}${m[2]}');
    final out = <String>[];
    for (final line in s.split('\n')) {
      final t = line.trim();
      if (t.isEmpty) {
        out.add('');
        continue;
      }
      if (out.isNotEmpty &&
          out.last.isNotEmpty &&
          !RegExp(r'[.!?:;]$').hasMatch(out.last) &&
          RegExp(r'^\p{Ll}', unicode: true).hasMatch(t)) {
        out[out.length - 1] = '${out.last} $t';
      } else {
        out.add(t);
      }
    }
    s = out.join('\n');
  }
  s = s.split('\n').map((l) => l.trimRight()).join('\n');
  return s.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

/// Marks short stand-alone title-like lines as "## Heading" so sections survive.
String _markHeadings(String s) {
  final lines = s.split('\n');
  final out = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final t = lines[i].trim();
    final prevBlank = i == 0 || lines[i - 1].trim().isEmpty;
    final next = i + 1 < lines.length ? lines[i + 1].trim() : '';
    if (prevBlank && next.length >= 25 && _looksLikeHeading(t)) {
      out.add('## $t');
    } else {
      out.add(lines[i]);
    }
  }
  return out.join('\n');
}

bool _looksLikeHeading(String t) {
  if (t.isEmpty || t.length > 80 || t.startsWith('## ')) return false;
  if (RegExp(r'[.!?,;:]$').hasMatch(t) || _bulletRe.hasMatch(t)) return false;
  final words = t.split(RegExp(r'\s+'));
  if (words.length > 10) return false;
  if (RegExp(r'\p{L}', unicode: true).allMatches(t).length < 3) return false;
  final upper = t == t.toUpperCase();
  final numbered = RegExp(r'^\d+(\.\d+)*[.)]?\s+\p{Lu}', unicode: true).hasMatch(t);
  final capital = words.where((w) => RegExp(r'^\p{Lu}', unicode: true).hasMatch(w)).length;
  return upper || numbered || capital >= (words.length * 0.6).ceil();
}

String _codePoint(int? cp) =>
    (cp == null || cp <= 0 || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF))
        ? ''
        : String.fromCharCode(cp);

/// Decodes XML/HTML entities. `&amp;` is decoded LAST so "&amp;lt;" stays "&lt;".
String _decodeEntities(String s) {
  if (!s.contains('&')) return s;
  var out = s.replaceAllMapped(
      RegExp(r'&#[xX]([0-9a-fA-F]+);'), (m) => _codePoint(int.tryParse(m[1]!, radix: 16)));
  out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) => _codePoint(int.tryParse(m[1]!)));
  return out
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&rsquo;', '\u2019')
      .replaceAll('&lsquo;', '\u2018')
      .replaceAll('&rdquo;', '\u201D')
      .replaceAll('&ldquo;', '\u201C')
      .replaceAll('&ndash;', '\u2013')
      .replaceAll('&mdash;', '\u2014')
      .replaceAll('&hellip;', '\u2026')
      .replaceAll('&amp;', '&');
}

// ───────────────────────── Extractors (run in isolates) ─────────────────────────

Map<String, Object> _extractPdf(String path) {
  final bytes = File(path).readAsBytesSync();
  PdfDocument doc;
  try {
    doc = PdfDocument(inputBytes: bytes);
  } catch (_) {
    throw const DocumentStudyException(
        'This PDF could not be opened. It may be damaged or password-protected.');
  }
  try {
    final extractor = PdfTextExtractor(doc);
    final pages = doc.pages.count;
    final sb = StringBuffer();
    var failed = 0;
    var blank = 0;
    for (var i = 0; i < pages; i++) {
      try {
        final t = extractor.extractText(startPageIndex: i, endPageIndex: i);
        if (t.trim().isEmpty) {
          blank++;
        } else {
          sb.write('$t\n\n');
        }
      } catch (_) {
        failed++;
      }
    }
    final notices = <String>[];
    if (failed > 0) notices.add('$failed page(s) could not be read and were skipped.');
    if (blank > 0 && blank < pages) {
      notices.add('$blank page(s) had no readable text (probably pictures or scans).');
    }
    return {'text': sb.toString(), 'notices': notices};
  } finally {
    doc.dispose();
  }
}

Archive _openZip(String path, String friendlyName) {
  try {
    return ZipDecoder().decodeBytes(File(path).readAsBytesSync(), verify: true);
  } catch (_) {
    throw DocumentStudyException(
        'This file is damaged or is not a real $friendlyName document.');
  }
}

Map<String, Object> _extractDocx(String path) {
  final archive = _openZip(path, 'Word (.docx)');
  ArchiveFile? entry;
  for (final f in archive.files) {
    if (f.name == 'word/document.xml') {
      entry = f;
      break;
    }
  }
  if (entry == null || !entry.isFile) {
    throw const DocumentStudyException(
        'This DOCX file does not contain a readable Word document body.');
  }
  final xml = utf8.decode(entry.content as List<int>, allowMalformed: true);
  final token = RegExp(
      r'<w:tbl\b[^>]*>|</w:tbl>|</w:tc>|</w:tr>|<w:p(?:\s[^>/]*)?>[\s\S]*?</w:p>');
  final out = StringBuffer();
  final row = StringBuffer();
  var depth = 0;
  for (final m in token.allMatches(xml)) {
    final t = m[0]!;
    if (t.startsWith('<w:tbl')) {
      depth++;
    } else if (t == '</w:tbl>') {
      if (depth > 0) depth--;
    } else if (t == '</w:tc>') {
      row.write(' | ');
    } else if (t == '</w:tr>') {
      final line = row.toString().replaceAll(RegExp(r'\s*\|\s*$'), '').trim();
      row.clear();
      if (line.isNotEmpty) out.write('$line\n\n');
    } else {
      final text = _docxParagraph(t);
      if (depth > 0) {
        row.write(text);
        continue;
      }
      if (text.isEmpty) continue;
      final style = RegExp(r'<w:pStyle\s+w:val="([^"]*)"').firstMatch(t)?.group(1) ?? '';
      if (RegExp(r'^(heading|title)', caseSensitive: false)
          .hasMatch(style.replaceAll(' ', ''))) {
        out.write('## $text\n\n');
      } else if (t.contains('<w:numPr>')) {
        out.write('- $text\n');
      } else {
        out.write('$text\n\n');
      }
    }
  }
  final notices = <String>[];
  final pics = RegExp(r'<w:drawing\b|<w:pict\b').allMatches(xml).length;
  if (pics > 0) {
    notices.add('This document contains $pics picture(s). Text inside pictures is not read offline.');
  }
  return {'text': out.toString(), 'notices': notices};
}

String _docxParagraph(String p) {
  final sb = StringBuffer();
  final re = RegExp(r'<w:t(?:\s[^>/]*)?>([\s\S]*?)</w:t>|<w:tab\s*/>|<w:br\s*/>|<w:cr\s*/>');
  for (final m in re.allMatches(p)) {
    final g = m.group(1);
    sb.write(g ?? ' ');
  }
  return _decodeEntities(sb.toString()).replaceAll(RegExp(r'\s+'), ' ').trim();
}

String? _attr(String tag, String name) =>
    RegExp('(?:^|\\s)${RegExp.escape(name)}="([^"]*)"').firstMatch(tag)?.group(1);

List<String> _pptxParagraphs(String xml) {
  final out = <String>[];
  for (final m in RegExp(r'<a:p(?:\s[^>/]*)?>[\s\S]*?</a:p>').allMatches(xml)) {
    final p = m[0]!.replaceAll(RegExp(r'<a:fld\b[\s\S]*?</a:fld>'), '');
    final sb = StringBuffer();
    for (final r in RegExp(r'<a:t(?:\s[^>/]*)?>([\s\S]*?)</a:t>|<a:br\s*/>').allMatches(p)) {
      sb.write(r.group(1) ?? ' ');
    }
    final t = _decodeEntities(sb.toString()).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isNotEmpty) out.add(t);
  }
  return out;
}

List<String> _pptxTableRows(String tbl) {
  final rows = <String>[];
  for (final r in RegExp(r'<a:tr\b[\s\S]*?</a:tr>').allMatches(tbl)) {
    final cells = <String>[];
    for (final c in RegExp(r'<a:tc\b[\s\S]*?</a:tc>').allMatches(r[0]!)) {
      cells.add(_pptxParagraphs(c[0]!).join(' '));
    }
    if (cells.any((c) => c.isNotEmpty)) rows.add(cells.join(' | '));
  }
  return rows;
}

String _slideList(List<int> n) {
  final shown = n.take(8).join(', ');
  return n.length > 8 ? '$shown and ${n.length - 8} more' : shown;
}

Map<String, Object> _extractPptx(String path) {
  final archive = _openZip(path, 'PowerPoint (.pptx)');
  final byName = <String, ArchiveFile>{};
  for (final f in archive.files) {
    if (f.isFile) byName[f.name] = f;
  }
  String? read(String name) {
    final f = byName[name];
    return f == null ? null : utf8.decode(f.content as List<int>, allowMalformed: true);
  }

  // 1) Slide order as defined by the presentation (not by file name).
  final slidePaths = <String>[];
  final pres = read('ppt/presentation.xml');
  final rels = read('ppt/_rels/presentation.xml.rels');
  if (pres != null && rels != null) {
    final targets = <String, String>{};
    for (final m in RegExp(r'<Relationship\b[^>]*>').allMatches(rels)) {
      final id = _attr(m[0]!, 'Id');
      final target = _attr(m[0]!, 'Target');
      if (id != null && target != null) targets[id] = target;
    }
    for (final m in RegExp(r'<p:sldId\b[^>]*>').allMatches(pres)) {
      final rid = _attr(m[0]!, 'r:id');
      final target = rid == null ? null : targets[rid];
      if (target == null) continue;
      final p = target.startsWith('/') ? target.substring(1) : 'ppt/$target';
      if (byName.containsKey(p)) slidePaths.add(p);
    }
  }
  if (slidePaths.isEmpty) {
    final found = byName.keys
        .where((k) => RegExp(r'^ppt/slides/slide\d+\.xml$').hasMatch(k))
        .toList()
      ..sort((a, b) => int.parse(RegExp(r'(\d+)\.xml$').firstMatch(a)![1]!)
          .compareTo(int.parse(RegExp(r'(\d+)\.xml$').firstMatch(b)![1]!)));
    slidePaths.addAll(found);
  }
  if (slidePaths.isEmpty) {
    throw const DocumentStudyException('This presentation does not contain any slides.');
  }

  // 2) Text per slide, in reading order, with the slide title as a heading.
  final shapeRe = RegExp(r'<p:sp(?:\s[^>/]*)?>[\s\S]*?</p:sp>|<a:tbl>[\s\S]*?</a:tbl>');
  final sb = StringBuffer();
  final imageOnly = <int>[];
  final diagrams = <int>[];
  var empty = 0;
  var withPictures = 0;
  var slideNo = 0;
  for (final path in slidePaths) {
    slideNo++;
    final xml = read(path) ?? '';
    String? title;
    final body = <String>[];
    for (final m in shapeRe.allMatches(xml)) {
      final block = m[0]!;
      if (block.startsWith('<a:tbl')) {
        body.addAll(_pptxTableRows(block));
        continue;
      }
      final type = RegExp(r'<p:ph\b[^>]*?\btype="([^"]*)"').firstMatch(block)?.group(1);
      if (type == 'ftr' || type == 'sldNum' || type == 'dt') continue;
      final paras = _pptxParagraphs(block);
      if (paras.isEmpty) continue;
      if (type == 'title' || type == 'ctrTitle') {
        title = title == null ? paras.join(' ') : '$title ${paras.join(' ')}';
      } else {
        body.addAll(paras);
      }
    }
    final hasPic = xml.contains('<p:pic');
    if (xml.contains('drawingml/2006/diagram') || xml.contains('drawingml/2006/chart')) {
      diagrams.add(slideNo);
    }
    if (title == null && body.isEmpty) {
      if (hasPic) {
        imageOnly.add(slideNo);
      } else {
        empty++;
      }
      continue;
    }
    if (hasPic) withPictures++;
    final heading = (title != null && title.trim().isNotEmpty) ? title.trim() : 'Slide $slideNo';
    sb.write('## $heading\n');
    for (final line in body) {
      sb.write('- $line\n');
    }
    sb.write('\n');
  }

  final notices = <String>[];
  if (imageOnly.isNotEmpty) {
    notices.add(
        'Slide(s) ${_slideList(imageOnly)} contain only pictures. Text that exists only inside images cannot be read offline.');
  }
  if (withPictures > 0) {
    notices.add('$withPictures slide(s) also contain pictures; any text inside those pictures was not read.');
  }
  if (diagrams.isNotEmpty) {
    notices.add('Text inside charts or SmartArt on slide(s) ${_slideList(diagrams)} is not extracted.');
  }
  if (empty > 0) notices.add('$empty empty slide(s) were skipped.');
  return {'text': sb.toString(), 'notices': notices};
}

String _decodeText(List<int> bytes) {
  String utf16(List<int> b, bool le) {
    final units = <int>[];
    for (var i = 0; i + 1 < b.length; i += 2) {
      units.add(le ? (b[i] | (b[i + 1] << 8)) : ((b[i] << 8) | b[i + 1]));
    }
    return String.fromCharCodes(units);
  }

  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) return utf16(bytes.sublist(2), true);
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) return utf16(bytes.sublist(2), false);
  var b = bytes;
  if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) b = b.sublist(3);
  try {
    return utf8.decode(b);
  } on FormatException {
    // Not UTF-8 (e.g. an old Windows file): decode byte-for-byte instead of
    // turning every accented letter into a replacement character.
    return latin1.decode(b);
  }
}

Map<String, Object> _extractPlain(String path) {
  var s = _decodeText(File(path).readAsBytesSync());
  final lower = s.toLowerCase();
  if (lower.contains('<html') || lower.contains('<body')) {
    s = s
        .replaceAll(RegExp(r'<(script|style)[^>]*>[\s\S]*?</\1>', caseSensitive: false), ' ')
        .replaceAllMapped(RegExp(r'<h[1-6][^>]*>([\s\S]*?)</h[1-6]>', caseSensitive: false),
            (m) => '\n\n## ${m[1]!.replaceAll(RegExp(r'<[^>]+>'), '')}\n\n')
        .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '\n- ')
        .replaceAll(RegExp(r'</(p|div|tr|ul|ol|table)>|<br\s*/?>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'<[^>]+>'), ' ');
    s = _decodeEntities(s);
  } else {
    s = s.split('\n').map((l) {
      final h = RegExp(r'^\s*#{1,6}\s+(.+)$').firstMatch(l);
      return h == null ? l : '## ${h[1]}';
    }).join('\n');
  }
  return {'text': s, 'notices': <String>[]};
}

// ───────────────────────── Text analysis ─────────────────────────

const Set<String> _stop = {
  'the','and','for','that','with','this','from','are','was','were','has','have','had','not','but','you','your','their','they','them','its','into','than','then','when','where','what','which','who','how','why','can','could','would','should','will','may','might','also','such','these','those','been','being','there','here','about','over','under','between','through','during','after','before','because','while','more','most','some','many','each','any','all','one','two','three','a','an','of','to','in','on','at','by','as','or','is','it','be','if','we','he','she','his','her','our','i','does','did','do','done','other','another','only','just','very','using','used','use','however','thus','within','without','both','either','neither','per','via'
};

final RegExp _wordRe = RegExp(r"[\p{L}][\p{L}\p{N}'’-]*", unicode: true);

String _trimWord(String w) {
  var x = w.toLowerCase();
  while (x.isNotEmpty && (x.endsWith('-') || x.endsWith("'") || x.endsWith('’'))) {
    x = x.substring(0, x.length - 1);
  }
  return x;
}

List<String> _words(String s) {
  final out = <String>[];
  for (final m in _wordRe.allMatches(s)) {
    final w = _trimWord(m[0]!);
    if (w.length >= 3 && !_stop.contains(w)) out.add(w);
  }
  return out;
}

Set<String> _wordSet(String s) => _words(s).toSet();

Map<String, int> _frequencies(String text) {
  final f = <String, int>{};
  for (final w in _words(text)) {
    f[w] = (f[w] ?? 0) + 1;
  }
  return f;
}

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

Set<String> _normSet(String s) => _norm(s).split(' ').where((w) => w.isNotEmpty).toSet();

double _jaccard(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return 0;
  final inter = a.intersection(b).length;
  return inter / (a.length + b.length - inter);
}

Set<String> _contentStems(String s) => _words(s)
    .where((w) => w.length >= 4)
    .map((w) => w.length > 5 ? w.substring(0, 5) : w)
    .toSet();

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String _stripEnd(String s) => s.trim().replaceAll(RegExp(r'[\s.!?;:,]+$'), '');

String _ensurePeriod(String s) {
  final t = s.trim();
  return RegExp(r'[.!?]["”’)]?$').hasMatch(t) ? t : '$t.';
}

const Set<String> _abbreviations = {
  'dr','mr','mrs','ms','prof','sr','jr','st','vs','etc','fig','figs','eq','no','nos','vol','inc','ltd','co','dept','approx','al','cf','ca','esp','eg','ie','e.g','i.e','u.s','u.k','ph.d','a.m','p.m'
};

bool _endsWithAbbreviation(String before) {
  final parts = before.trimRight().split(' ');
  var tok = parts.isEmpty ? '' : parts.last;
  tok = tok.replaceAll(RegExp('^[("\'\\[\u201C\u2018]+'), '').toLowerCase();
  if (tok.isEmpty) return false;
  if (_abbreviations.contains(tok)) return true;
  if (RegExp(r'^\p{L}$', unicode: true).hasMatch(tok)) return true; // initial: "J."
  return RegExp(r'^(?:\p{L}\.)+\p{L}$', unicode: true).hasMatch(tok);
}

/// Sentence splitter that does not break on abbreviations, initials or decimals.
List<String> _splitSentences(String para) {
  final text = para.replaceAll(RegExp(r'\s+'), ' ').trim();
  final out = <String>[];
  var start = 0;
  final re = RegExp(
      r'''([.!?]+["')\]\u201D\u2019]*)\s+(?=["'(\[\u201C\u2018]?[\p{Lu}\p{N}])''',
      unicode: true);
  for (final m in re.allMatches(text)) {
    final punct = m.group(1)!;
    final end = m.start + punct.length;
    if (punct == '.' && _endsWithAbbreviation(text.substring(start, m.start))) continue;
    out.add(text.substring(start, end).trim());
    start = m.end;
  }
  if (start < text.length) out.add(text.substring(start).trim());
  return out.where((s) => s.isNotEmpty).toList();
}

class _Block {
  _Block(this.section, this.text, this.isList);
  final String section;
  final String text;
  final bool isList;
}

class _Unit {
  _Unit(this.text, this.section, {this.isItem = false});
  final String text;
  final String section;
  final bool isItem;
}

List<_Block> _blocks(String text) {
  final blocks = <_Block>[];
  var section = '';
  final para = StringBuffer();
  void flush() {
    final t = para.toString().trim();
    para.clear();
    if (t.isNotEmpty) blocks.add(_Block(section, t, false));
  }

  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) {
      flush();
      continue;
    }
    if (line.startsWith('## ')) {
      flush();
      section = line.substring(3).trim();
      continue;
    }
    final m = _bulletRe.firstMatch(raw);
    if (m != null) {
      flush();
      final item = raw.substring(m.end).trim();
      if (item.isNotEmpty) blocks.add(_Block(section, item, true));
      continue;
    }
    if (para.isNotEmpty) para.write(' ');
    para.write(line);
  }
  flush();
  return blocks;
}

List<_Unit> _units(List<_Block> blocks) {
  final out = <_Unit>[];
  for (final b in blocks) {
    if (b.isList) {
      out.add(_Unit(b.text.trim(), b.section, isItem: true));
    } else {
      for (final s in _splitSentences(b.text)) {
        out.add(_Unit(s, b.section));
      }
    }
  }
  return out;
}

// ───────────────────────── Summary ─────────────────────────

class _SummaryInput {
  const _SummaryInput(this.text, this.maxSentences);
  final String text;
  final int? maxSentences;
}

final RegExp _cueRe = RegExp(
    r'\b(in conclusion|therefore|as a result|in summary|important|key|significant|main|essential|defined as|refers to)\b',
    caseSensitive: false);

String _summarizeText(_SummaryInput input) {
  final blocks = _blocks(input.text);
  // Slide bullet runs become one "Title: a; b; c." unit so a slide stays together.
  final units = <_Unit>[];
  var i = 0;
  while (i < blocks.length) {
    final b = blocks[i];
    if (b.isList) {
      var j = i;
      final items = <String>[];
      while (j < blocks.length && blocks[j].isList && blocks[j].section == b.section) {
        items.add(_stripEnd(blocks[j].text));
        j++;
      }
      if (items.length >= 2) {
        final body = items.join('; ');
        units.add(_Unit(b.section.isEmpty ? '$body.' : '${b.section}: $body.', b.section));
      } else {
        units.add(_Unit(_ensurePeriod(items.first), b.section));
      }
      i = j;
    } else {
      for (final s in _splitSentences(b.text)) {
        units.add(_Unit(s, b.section));
      }
      i++;
    }
  }
  if (units.isEmpty) return '';

  final cand = units.where((u) => _words(u.text).length >= 5 && u.text.length <= 600).toList();
  final pool = cand.isEmpty ? units : cand;
  final target = input.maxSentences ?? math.max(6, math.min(14, pool.length ~/ 10));
  if (pool.length <= target) return _formatSummary(pool);

  final freq = _frequencies(input.text);
  double score(_Unit u, int index) {
    final ws = _words(u.text);
    if (ws.isEmpty) return 0;
    var sum = 0.0;
    for (final w in ws) {
      sum += math.log(1 + (freq[w] ?? 0));
    }
    var s = sum / math.sqrt(ws.length);
    if (index == 0) s *= 1.3;
    if (index > 0 && pool[index - 1].section != u.section) s *= 1.2; // opens a section
    if (_cueRe.hasMatch(u.text)) s *= 1.15;
    if (ws.length > 45) s *= 0.85;
    return s;
  }

  // Chunk the document so every part contributes, however long it is.
  const chunkChars = 8000;
  final chunks = <List<int>>[];
  var cur = <int>[];
  var len = 0;
  for (var k = 0; k < pool.length; k++) {
    cur.add(k);
    len += pool[k].text.length;
    if (len >= chunkChars) {
      chunks.add(cur);
      cur = <int>[];
      len = 0;
    }
  }
  if (cur.isNotEmpty) chunks.add(cur);

  final totalLen = pool.fold<int>(0, (a, u) => a + u.text.length);
  final chosen = <int>[];
  final chosenSets = <Set<String>>[];
  for (final chunk in chunks) {
    final chunkLen = chunk.fold<int>(0, (a, k) => a + pool[k].text.length);
    final quota = math.max(1, (target * chunkLen / totalLen).round());
    final ranked = chunk.toList()
      ..sort((a, b) => score(pool[b], b).compareTo(score(pool[a], a)));
    var taken = 0;
    for (final k in ranked) {
      if (taken >= quota) break;
      final set = _wordSet(pool[k].text);
      if (chosenSets.any((s) => _jaccard(s, set) >= 0.55)) continue; // avoid repetition
      chosen.add(k);
      chosenSets.add(set);
      taken++;
    }
  }
  chosen.sort();
  return _formatSummary(chosen.map((k) => pool[k]).toList());
}

String _formatSummary(List<_Unit> picked) {
  final sb = StringBuffer();
  String? lastSection;
  for (final u in picked) {
    if (u.section != lastSection) {
      if (sb.isNotEmpty) sb.write('\n\n');
      if (u.section.isNotEmpty && !u.text.startsWith('${u.section}:')) sb.write('${u.section}\n');
      lastSection = u.section;
    } else {
      sb.write(' ');
    }
    sb.write(u.text);
  }
  return sb.toString().trim();
}

// ───────────────────────── Question generation ─────────────────────────

class _QuestionInput {
  const _QuestionInput(this.text, this.count, this.difficulty, this.seed);
  final String text;
  final int count;
  final String difficulty;
  final int? seed;
}

Map<String, Object?> _buildStudySet(_QuestionInput input) {
  final gen = _Generator(input.text, math.Random(input.seed));
  return gen.build(input.count, input.difficulty);
}

/// One fact found in the source text. [kind] is one of:
/// def (term is/means detail), rel (term leads to/requires detail),
/// cause (effect because cause) or abbr (ABC stands for Full Name).
class _Fact {
  _Fact({
    required this.kind,
    required this.term,
    required this.verb,
    required this.detail,
    required this.sentence,
    required this.section,
  }) : short = _shortDetail(detail);

  final String kind;
  final String term;
  final String verb;
  final String detail;
  final String sentence;
  final String section;

  /// A complete-but-concise version of [detail] for answer options, or null
  /// when it cannot be shortened without cutting a clause in half.
  final String? short;
}

String? _shortDetail(String det) {
  if (det.length <= 150) return det;
  for (final sep in ['; ', ', which ', ', and ', ', while ', ' — ', ' – ', ', but ']) {
    final i = det.indexOf(sep);
    if (i >= 30 && i <= 150) return det.substring(0, i);
  }
  return null;
}

final RegExp _defRe = RegExp(
  r'^(?:an?\s+|the\s+)?(?<term>[\p{L}][\p{L}\p{N}\x27’ -]{1,48}?)\s+(?<verb>is defined as|are defined as|can be defined as|is known as|are known as|refers to|refer to|is called|are called|means|is|are)\s+(?<det>\S.{10,})$',
  caseSensitive: false,
  unicode: true,
);

final RegExp _colonRe = RegExp(
  r'^(?<term>[\p{L}][^:]{1,48}):\s+(?<det>\S.{10,})$',
  unicode: true,
);

final RegExp _relRe = RegExp(
  r'^(?<term>[\p{L}][^,;:()]{2,60}?)\s+(?<verb>leads to|lead to|results in|result in|is caused by|are caused by|causes|cause|produces|produce|enables|enable|requires|require|depends on|depend on|consists of|consist of|is composed of|are composed of|contains|contain|includes|include|is used to|are used to|is used for|are used for|allows|allow|prevents|prevent|increases|increase|decreases|decrease|reduces|reduce)\s+(?<det>\S.{7,})$',
  caseSensitive: false,
  unicode: true,
);

final RegExp _causeRe = RegExp(
  r'^(?<effect>[^;]{12,}?),?\s+because\s+(?<cause>\S.{8,})$',
  caseSensitive: false,
  unicode: true,
);

final RegExp _badDetStart = RegExp(
    r'^(that|because|when|if|whether|why|how|not|also)\b',
    caseSensitive: false);

const Set<String> _badTerms = {
  'it','this','that','these','those','they','he','she','there','which','who','what','we','you','i','its','their','his','her',
  'note','example','examples','tip','warning','important','definition','summary','objective','objectives','goal','answer','question','source','figure','table','step'
};

bool _goodTerm(String t) {
  final term = t.trim();
  if (term.length < 3) return false;
  final words = term.split(RegExp(r'\s+'));
  if (words.length > 5) return false;
  if (_badTerms.contains(words.first.toLowerCase()) || _badTerms.contains(term.toLowerCase())) {
    return false;
  }
  return words.any((w) => w.length >= 3 && !_stop.contains(w.toLowerCase()));
}

/// "Central Processing Unit (CPU)" → ("CPU", "Central Processing Unit").
(String, String)? _abbrOf(String s) {
  final m = RegExp(r'\((?<abbr>\p{Lu}[\p{Lu}\p{N}]{1,7})\)', unicode: true).firstMatch(s);
  if (m == null) return null;
  final abbr = m.namedGroup('abbr')!;
  final words = s.substring(0, m.start).trim().split(RegExp(r'\s+'));
  const connectors = {'of', 'and', 'the', 'for', 'in', 'on'};
  for (var k = math.min(8, words.length); k >= 2; k--) {
    final slice = words.sublist(words.length - k);
    if (connectors.contains(slice.first.toLowerCase())) continue;
    final caps = slice.where((w) => RegExp(r'^\p{Lu}', unicode: true).hasMatch(w)).toList();
    final initials = caps.map((w) => w[0].toUpperCase()).join();
    if (initials == abbr && caps.length >= 2) return (abbr, slice.join(' '));
  }
  return null;
}

List<_Fact> _extractFacts(List<_Unit> units) {
  final facts = <_Fact>[];
  for (final u in units) {
    final s = u.text.trim();
    if (s.length < 25 || s.length > 320) continue;
    if (s.split(RegExp(r'\s+')).length < 5) continue;

    final ab = _abbrOf(s);
    if (ab != null) {
      facts.add(_Fact(kind: 'abbr', term: ab.$1, verb: 'stands for', detail: ab.$2, sentence: s, section: u.section));
    }

    final cause = _causeRe.firstMatch(s);
    if (cause != null) {
      final effect = _stripEnd(cause.namedGroup('effect')!);
      final why = _stripEnd(cause.namedGroup('cause')!);
      if (effect.split(RegExp(r'\s+')).length >= 3 && why.split(RegExp(r'\s+')).length >= 3) {
        facts.add(_Fact(kind: 'cause', term: effect, verb: 'because', detail: why, sentence: s, section: u.section));
        continue;
      }
    }

    final colon = _colonRe.firstMatch(s);
    if (colon != null) {
      final term = colon.namedGroup('term')!.trim();
      final det = _stripEnd(colon.namedGroup('det')!);
      if (_goodTerm(term) && det.length >= 12 && !_badDetStart.hasMatch(det)) {
        facts.add(_Fact(kind: 'def', term: term, verb: ':', detail: det, sentence: s, section: u.section));
        continue;
      }
    }

    final d = _defRe.firstMatch(s);
    if (d != null) {
      final term = d.namedGroup('term')!.trim();
      final det = _stripEnd(d.namedGroup('det')!);
      if (_goodTerm(term) && det.length >= 12 && !_badDetStart.hasMatch(det)) {
        facts.add(_Fact(
            kind: 'def', term: term, verb: d.namedGroup('verb')!.toLowerCase(),
            detail: det, sentence: s, section: u.section));
        continue;
      }
    }

    final r = _relRe.firstMatch(s);
    if (r != null) {
      final term = r.namedGroup('term')!.trim();
      final det = _stripEnd(r.namedGroup('det')!);
      if (_goodTerm(term) && term.split(RegExp(r'\s+')).length <= 7 && !_badDetStart.hasMatch(det)) {
        facts.add(_Fact(
            kind: 'rel', term: term, verb: r.namedGroup('verb')!.toLowerCase(),
            detail: det, sentence: s, section: u.section));
      }
    }
  }
  return facts;
}

// Whole-word helpers that avoid RegExp.escape (unicode-mode safe).
bool _isWordChar(String ch) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(ch);

List<int> _findWord(String text, String term) {
  final lt = text.toLowerCase();
  final tt = term.toLowerCase();
  if (lt.length != text.length || tt.isEmpty) return const [];
  final hits = <int>[];
  var from = 0;
  while (true) {
    final i = lt.indexOf(tt, from);
    if (i < 0) break;
    final before = i == 0 ? '' : lt[i - 1];
    final after = i + tt.length >= lt.length ? '' : lt[i + tt.length];
    if ((before.isEmpty || !_isWordChar(before)) && (after.isEmpty || !_isWordChar(after))) {
      hits.add(i);
    }
    from = i + tt.length;
  }
  return hits;
}

String _maskTerm(String text, String term, String repl) {
  var out = text;
  // Mask the term and its simple plural.
  for (final t in [term, '${term}s', '${term}es']) {
    final hits = _findWord(out, t);
    for (final i in hits.reversed) {
      out = out.replaceRange(i, i + t.length, repl);
    }
  }
  return out;
}

class _Slot {
  _Slot(this.gen, this.weight);
  final Iterable<Map<String, dynamic>?> Function() gen;
  final double weight;
}

class _Generator {
  _Generator(String text, this.rng) : normSource = _norm(text) {
    units = _units(_blocks(text));
    unitNorms = units.map((u) => _norm(u.text)).toList();
    var all = _extractFacts(units);
    if (all.length > 1500) {
      final step = all.length / 1500;
      all = [for (var i = 0; i < 1500; i++) all[(i * step).floor()]];
    }
    facts = all;
    final freq = _frequencies(text);
    final entries = freq.entries.where((e) => e.value >= 2 && e.key.length >= 6).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    keyTerms = entries.take(300).map((e) => e.key).toSet();
    for (final u in units) {
      sectionWords.putIfAbsent(u.section, () => <String>{}).addAll(_words(u.text));
    }
  }

  final math.Random rng;
  final String normSource;
  late final List<_Unit> units;
  late final List<String> unitNorms;
  late final List<_Fact> facts;
  late final Set<String> keyTerms;
  final Map<String, Set<String>> sectionWords = {};

  List<T> _shuffled<T>(Iterable<T> it) => List<T>.of(it)..shuffle(rng);

  // ---- assembly ----

  Map<String, Object?> build(int count, String difficulty) {
    final diff = difficulty.toLowerCase();
    final slots = diff == 'easy' ? _easy() : (diff == 'hard' ? _hard() : _medium());
    final want = count.clamp(1, 30);
    final accepted = <Map<String, dynamic>>[];
    final sigs = <Set<String>>[];
    final used = <String, int>{};
    final answers = <String>{};

    bool accept(Map<String, dynamic>? q, int maxUse) {
      if (q == null || !_valid(q)) return false;
      final key = _norm('${q['support']}');
      if ((used[key] ?? 0) >= maxUse) return false;
      final sig = _normSet('${q['question']}');
      for (final s in sigs) {
        if (_jaccard(sig, s) >= 0.8) return false;
      }
      if (q['type'] == 'mcq' && !answers.add('${q['type']}|${_norm('${q['answer']}')}')) return false;
      q['difficulty'] = difficulty;
      accepted.add(q);
      sigs.add(sig);
      used[key] = (used[key] ?? 0) + 1;
      return true;
    }

    int fill(Iterable<Map<String, dynamic>?> cands, int need, int maxUse) {
      var got = 0;
      for (final c in cands) {
        if (got >= need) break;
        if (accept(c, maxUse)) got++;
      }
      return got;
    }

    // Quotas by weight (largest remainder).
    final totalW = slots.fold<double>(0, (a, s) => a + s.weight);
    final raw = [for (final s in slots) want * s.weight / totalW];
    final quota = [for (final r in raw) r.floor()];
    var left = want - quota.fold<int>(0, (a, b) => a + b);
    final order = List<int>.generate(slots.length, (i) => i)
      ..sort((a, b) => (raw[b] - raw[b].floor()).compareTo(raw[a] - raw[a].floor()));
    for (var k = 0; left > 0; k++, left--) {
      quota[order[k % order.length]]++;
    }
    for (var i = 0; i < slots.length; i++) {
      fill(slots[i].gen(), quota[i], 1);
    }
    // Spill any shortfall into the same level's other generators.
    for (final maxUse in [1, 2]) {
      var progress = true;
      while (accepted.length < want && progress) {
        progress = false;
        for (final s in slots) {
          if (accepted.length >= want) break;
          if (fill(s.gen(), 1, maxUse) > 0) progress = true;
        }
      }
    }
    if (accepted.length > want) accepted.removeRange(want, accepted.length);

    String? notice;
    if (accepted.length < 3) {
      accepted.clear();
      notice =
          'This document does not contain enough clear definitions, facts or explanations to build reliable $difficulty questions. Try a longer or more detailed document, or another difficulty. Nothing was invented to fill the gap.';
    } else if (accepted.length < want) {
      notice =
          'Built ${accepted.length} of the $want questions requested. The source only supports that many reliable $difficulty questions; the rest were skipped instead of being made up.';
    }

    accepted.shuffle(rng);
    _placeAnswers(accepted);
    for (final q in accepted) {
      final opts = q['options'];
      if (q['needsOptions'] == true && opts is List) {
        final lines = <String>[
          for (var i = 0; i < opts.length; i++) '${'ABCD'[i]}. ${opts[i]}'
        ];
        q['cardQuestion'] = '${q['question']}\n\n${lines.join('\n')}';
      } else {
        q['cardQuestion'] = q['question'];
      }
      q.remove('needsOptions');
      q.remove('claim');
      q.remove('negated');
    }
    return {'questions': accepted, 'notice': notice};
  }

  /// Spreads the correct answer over every position instead of always option 1.
  void _placeAnswers(List<Map<String, dynamic>> qs) {
    final order = [0, 1, 2, 3];
    var k = 0;
    for (final q in qs) {
      final type = q['type'];
      if (type != 'mcq' && type != 'fill_blank') continue;
      final opts = List<String>.from(q['options'] as List);
      if (opts.length < 3) continue;
      if (k % 4 == 0) order.shuffle(rng);
      final target = order[k % 4] % opts.length;
      k++;
      final answer = '${q['answer']}';
      final others = opts.where((o) => o != answer).toList()..shuffle(rng);
      others.insert(target, answer);
      q['options'] = others;
    }
  }

  // ---- difficulty plans ----

  List<_Slot> _easy() => [
        _Slot(_defMcq, 0.35),
        _Slot(() => _trueFalse(subtle: false, relOnly: false), 0.20),
        _Slot(_numberQs, 0.20),
        _Slot(_fillBlank, 0.15),
        _Slot(_abbrQs, 0.10),
      ];

  List<_Slot> _medium() => [
        _Slot(_reverseDef, 0.30),
        _Slot(_relationMcq, 0.25),
        _Slot(_causeMcq, 0.15),
        _Slot(_defShort, 0.15),
        _Slot(() => _trueFalse(subtle: false, relOnly: true), 0.15),
      ];

  List<_Slot> _hard() => [
        _Slot(_twoClue, 0.30),
        _Slot(_notSupported, 0.25),
        _Slot(_sharedSubject, 0.20),
        _Slot(_reasonShort, 0.15),
        _Slot(() => _trueFalse(subtle: true, relOnly: false), 0.10),
      ];

  // ---- validation ----

  bool _valid(Map<String, dynamic> q) {
    final type = '${q['type']}';
    final question = '${q['question']}'.trim();
    final answer = '${q['answer']}'.trim();
    if (question.length < 15 || question.length > 520) return false;
    if (answer.isEmpty || answer.length > 260) return false;
    if ('('.allMatches(question).length != ')'.allMatches(question).length) return false;

    final runs = RegExp(r'_+').allMatches(question).map((m) => m[0]!.length).toList();
    if (runs.isNotEmpty && (runs.length != 1 || runs.first != 5)) return false;
    if (type == 'fill_blank' && runs.length != 1) return false;

    final negated = q['negated'] == true;
    final an = _norm(answer);
    final qn = _norm(question);

    if (type == 'mcq' || type == 'fill_blank') {
      final opts = q['options'];
      if (opts is! List || opts.length < 3 || opts.length > 4) return false;
      final texts = opts.map((o) => '$o').toList();
      final norms = texts.map(_norm).toList();
      if (norms.any((n) => n.isEmpty) || norms.toSet().length != norms.length) return false;
      if (!texts.contains(answer)) return false;
      for (var i = 0; i < norms.length; i++) {
        for (var j = 0; j < norms.length; j++) {
          if (i != j && norms[i].length >= 3 && norms[j].contains(norms[i])) return false;
        }
      }
      final otherMax = texts.where((t) => t != answer).map((t) => t.length).fold<int>(0, math.max);
      if (answer.length > 60 && answer.length > otherMax * 2.2) return false; // length giveaway
    } else if (type == 'true_false') {
      if (answer != 'True' && answer != 'False') return false;
      final claim = _norm('${q['claim'] ?? ''}');
      if (claim.isEmpty) return false;
      if ((answer == 'True') != normSource.contains(claim)) return false;
    } else if (type != 'short_answer') {
      return false;
    }

    if (type != 'true_false') {
      if (negated) {
        if (normSource.contains(an)) return false; // must be absent from the source
      } else {
        if (!normSource.contains(an)) return false; // must be supported by the source
        if (an.length >= 4 && qn.contains(an)) return false; // answer leaked in question
      }
    }
    if (!normSource.contains(_norm('${q['support']}'))) return false;
    return true;
  }

  // ---- helpers ----

  Map<String, dynamic> _mk({
    required String type,
    required String question,
    required String answer,
    List<String>? options,
    required String support,
    required String section,
    String? explanation,
    bool needsOptions = false,
    bool negated = false,
    String? claim,
  }) =>
      <String, dynamic>{
        'type': type,
        'question': question,
        'answer': answer,
        if (options != null) 'options': options,
        'explanation': explanation ?? _expl(support, section),
        'support': support,
        'section': section,
        'needsOptions': needsOptions,
        if (negated) 'negated': true,
        if (claim != null) 'claim': claim,
      };

  String _expl(String sentence, String section) {
    final s = sentence.length > 300 ? '${sentence.substring(0, 297)}…' : sentence;
    return section.isEmpty ? 'The source says: “$s”' : 'The source says: “$s” (Section: $section)';
  }

  String _stmt(_Fact f, {String? detail}) {
    final d = detail ?? f.short ?? f.detail;
    return _cap(f.verb == ':' ? '${f.term}: $d' : '${f.term} ${f.verb} $d');
  }

  List<String> _pickDetails(_Fact f, bool Function(_Fact) kindOk, {bool sameSectionOnly = false, int need = 3}) {
    final fShort = f.short!;
    final fSet = _wordSet(fShort);
    final fNorm = _norm(fShort);
    final cands = facts.where((g) {
      if (identical(g, f) || !kindOk(g) || g.short == null) return false;
      if (g.term.toLowerCase() == f.term.toLowerCase()) return false;
      if (sameSectionOnly && g.section != f.section) return false;
      final r = g.short!.length / fShort.length;
      if (r < 0.4 || r > 2.5) return false;
      return _jaccard(_wordSet(g.short!), fSet) < 0.4;
    }).toList();
    final same = _shuffled(cands.where((g) => g.section == f.section));
    final other = _shuffled(cands.where((g) => g.section != f.section));
    final out = <String>[];
    final seen = <String>{fNorm};
    for (final g in [...same, ...other]) {
      final n = _norm(g.short!);
      if (seen.contains(n) || n.contains(fNorm) || fNorm.contains(n)) continue;
      seen.add(n);
      out.add(g.short!);
      if (out.length >= need) break;
    }
    return out;
  }

  List<String> _pickTerms(_Fact f, int need, {List<String> avoidIn = const []}) {
    final fd = _norm(f.detail);
    final ft = _norm(f.term);
    final cands = facts.where((g) => g.kind == 'def' && g.term.toLowerCase() != f.term.toLowerCase()).toList();
    final same = _shuffled(cands.where((g) => g.section == f.section));
    final other = _shuffled(cands.where((g) => g.section != f.section));
    final out = <String>[];
    final seen = <String>{ft};
    for (final g in [...same, ...other]) {
      final tn = _norm(g.term);
      if (seen.contains(tn) || tn.contains(ft) || ft.contains(tn)) continue;
      if (fd.contains(tn) || avoidIn.any((s) => _norm(s).contains(tn))) continue;
      seen.add(tn);
      out.add(g.term);
      if (out.length >= need) break;
    }
    return out;
  }

  bool _contradictionSafe(String term, String detail) {
    final key = _words(detail).take(3).toList();
    if (key.isEmpty) return false;
    final t = _norm(term);
    for (final n in unitNorms) {
      if (n.contains(t) && key.every((w) => n.contains(w))) return false;
    }
    return true;
  }

  String? _falseStatement(_Fact f, {required bool sameSection}) {
    final fSet = _wordSet(f.detail);
    final pool = _shuffled(facts.where((g) =>
        g.kind == f.kind &&
        g.short != null &&
        g.term.toLowerCase() != f.term.toLowerCase() &&
        (!sameSection || g.section == f.section)));
    for (final g in pool) {
      if (_jaccard(_wordSet(g.short!), fSet) >= 0.25) continue;
      if (!_contradictionSafe(f.term, g.short!)) continue;
      final stmt = _stmt(f, detail: g.short);
      if (normSource.contains(_norm(stmt))) continue;
      return stmt;
    }
    return null;
  }

  // ---- EASY ----

  Iterable<Map<String, dynamic>?> _defMcq() sync* {
    var n = 0;
    for (final f in _shuffled(facts.where((f) => f.kind == 'def' && f.short != null))) {
      final wrong = _pickDetails(f, (g) => g.kind == 'def');
      if (wrong.length < 3) {
        yield null;
        continue;
      }
      final q = n++ % 2 == 0
          ? 'What is ${f.term}?'
          : 'Which statement correctly describes ${f.term}?';
      yield _mk(
        type: 'mcq',
        question: q,
        answer: _cap(f.short!),
        options: [_cap(f.short!), ...wrong.map(_cap)],
        support: f.sentence,
        section: f.section,
      );
    }
  }

  Iterable<Map<String, dynamic>?> _trueFalse({required bool subtle, required bool relOnly}) sync* {
    final pool = _shuffled(facts.where((f) =>
        f.short != null &&
        f.sentence.length <= 220 &&
        (relOnly ? f.kind == 'rel' : (f.kind == 'def' || f.kind == 'rel'))));
    var i = 0;
    for (final f in pool) {
      final makeTrue = i++ % 2 == 0;
      String claim;
      if (makeTrue) {
        claim = _ensurePeriod(_cap(f.sentence));
      } else {
        final fake = _falseStatement(f, sameSection: subtle);
        if (fake == null) {
          yield null;
          continue;
        }
        claim = _ensurePeriod(fake);
      }
      yield _mk(
        type: 'true_false',
        question: 'True or False: $claim',
        answer: makeTrue ? 'True' : 'False',
        options: ['True', 'False'],
        claim: claim,
        support: f.sentence,
        section: f.section,
        explanation: makeTrue
            ? 'True. ${_expl(f.sentence, f.section)}'
            : 'False. ${_expl(f.sentence, f.section)}',
      );
    }
  }

  Iterable<Map<String, dynamic>?> _fillBlank() sync* {
    for (final u in _shuffled(units.where((u) => !u.isItem && u.text.length >= 50 && u.text.length <= 200))) {
      final ms = _wordRe.allMatches(u.text).toList();
      if (ms.length < 8) continue;
      final cands = <RegExpMatch>[];
      for (var i = 1; i < ms.length; i++) {
        final w = _trimWord(ms[i][0]!);
        if (w.length >= 6 && keyTerms.contains(w) && _findWord(u.text, w).length == 1) cands.add(ms[i]);
      }
      if (cands.isEmpty) continue;
      final m = cands[rng.nextInt(cands.length)];
      final answer = m[0]!;
      final aw = _trimWord(answer);
      final sentenceNorm = _norm(u.text);
      // Distractors: other key terms of similar length that do not occur here.
      final here = sectionWords[u.section] ?? const <String>{};
      final pool = keyTerms.where((t) =>
          t != aw && (t.length - aw.length).abs() <= 4 && !sentenceNorm.contains(t)).toList();
      final away = _shuffled(pool.where((t) => !here.contains(t)));
      final near = _shuffled(pool.where((t) => here.contains(t)));
      final wrong = <String>[];
      for (final t in [...away, ...near]) {
        if (wrong.any((w) => w.contains(t) || t.contains(w))) continue;
        wrong.add(t);
        if (wrong.length >= 3) break;
      }
      if (wrong.length < 3) continue;
      final upper = RegExp(r'^\p{Lu}', unicode: true).hasMatch(answer);
      final opts = [answer, ...wrong.map((w) => upper ? _cap(w) : w)];
      yield _mk(
        type: 'fill_blank',
        question: 'Fill in the blank:\n\n${u.text.replaceRange(m.start, m.end, '_____')}',
        answer: answer,
        options: opts,
        support: u.text,
        section: u.section,
        needsOptions: true,
      );
    }
  }

  List<String>? _numericDistractors(String value) {
    final isPct = value.endsWith('%');
    final digits = RegExp(r'\d+(?:\.\d+)?').firstMatch(value)![0]!;
    final n = double.parse(digits);
    final out = <String>[];
    final seen = <String>{value};
    for (var tries = 0; tries < 40 && out.length < 3; tries++) {
      String cand;
      if (isPct) {
        final off = [-20, -15, -10, -5, 5, 10, 15, 20][rng.nextInt(8)];
        final v = n + off;
        if (v < 0 || (n <= 100 && v > 100)) continue;
        final txt = digits.contains('.') ? v.toStringAsFixed(1) : v.round().toString();
        cand = value.contains(' %') ? '$txt %' : '$txt%';
      } else {
        final off = (rng.nextInt(25) + 1) * (rng.nextBool() ? 1 : -1);
        final v = n.round() + off;
        if (v < 1000 || v > 2100) continue;
        cand = '$v';
      }
      if (seen.add(cand)) out.add(cand);
    }
    return out.length == 3 ? out : null;
  }

  Iterable<Map<String, dynamic>?> _numberQs() sync* {
    final re = RegExp(r'\b(?:1[5-9]\d{2}|20\d{2})\b|\b\d{1,3}(?:\.\d+)?\s?%');
    for (final u in _shuffled(units.where((u) => !u.isItem && u.text.length >= 45 && u.text.length <= 220))) {
      final ms = re.allMatches(u.text).toList();
      if (ms.length != 1) continue; // exactly one value, so the blank is unambiguous
      final m = ms.first;
      final value = m[0]!;
      final wrong = _numericDistractors(value);
      if (wrong == null) continue;
      yield _mk(
        type: 'fill_blank',
        question: 'Fill in the blank using the source:\n\n${u.text.replaceRange(m.start, m.end, '_____')}',
        answer: value,
        options: [value, ...wrong],
        support: u.text,
        section: u.section,
        needsOptions: true,
      );
    }
  }

  Iterable<Map<String, dynamic>?> _abbrQs() sync* {
    final ab = facts.where((f) => f.kind == 'abbr').toList();
    for (final f in _shuffled(ab)) {
      final question = 'What does ${f.term} stand for?';
      if (ab.length >= 4) {
        final wrong = <String>[];
        for (final g in _shuffled(ab.where((g) => g.term != f.term))) {
          if (!wrong.contains(g.detail)) wrong.add(g.detail);
          if (wrong.length >= 3) break;
        }
        if (wrong.length < 3) {
          yield null;
          continue;
        }
        yield _mk(type: 'mcq', question: question, answer: f.detail, options: [f.detail, ...wrong], support: f.sentence, section: f.section);
      } else {
        yield _mk(type: 'short_answer', question: question, answer: f.detail, support: f.sentence, section: f.section);
      }
    }
  }

  // ---- MEDIUM ----

  Iterable<Map<String, dynamic>?> _reverseDef() sync* {
    for (final f in _shuffled(facts.where((f) => f.kind == 'def' && f.short != null))) {
      if (_norm(f.short!).contains(_norm(f.term))) {
        yield null;
        continue;
      }
      final wrong = _pickTerms(f, 3);
      if (wrong.length < 3) {
        yield null;
        continue;
      }
      yield _mk(
        type: 'mcq',
        question: 'Which concept matches this description from the source?\n\n“${_cap(f.short!)}”',
        answer: _cap(f.term),
        options: [_cap(f.term), ...wrong.map(_cap)],
        support: f.sentence,
        section: f.section,
      );
    }
  }

  Iterable<Map<String, dynamic>?> _relationMcq() sync* {
    for (final f in _shuffled(facts.where((f) => f.kind == 'rel' && f.short != null))) {
      final wrong = _pickDetails(f, (g) => g.kind == 'rel');
      if (wrong.length < 3) {
        yield null;
        continue;
      }
      yield _mk(
        type: 'mcq',
        question: 'Based on the source, complete the statement:\n\n${_cap(f.term)} ${f.verb} _____.',
        answer: f.short!,
        options: [f.short!, ...wrong],
        support: f.sentence,
        section: f.section,
      );
    }
  }

  Iterable<Map<String, dynamic>?> _causeMcq() sync* {
    for (final f in _shuffled(facts.where((f) => f.kind == 'cause' && f.short != null))) {
      final wrong = _pickDetails(f, (g) => g.kind == 'cause');
      if (wrong.length < 3) {
        yield null;
        continue;
      }
      yield _mk(
        type: 'mcq',
        question: 'According to the source, which reason is given for this statement?\n\n“${_cap(f.term)}.”',
        answer: _cap(f.short!),
        options: [_cap(f.short!), ...wrong.map(_cap)],
        support: f.sentence,
        section: f.section,
      );
    }
  }

  Iterable<Map<String, dynamic>?> _defShort() sync* {
    for (final f in _shuffled(facts.where((f) => f.kind == 'def'))) {
      final answer = f.detail.length <= 220 ? f.detail : f.short;
      if (answer == null) {
        yield null;
        continue;
      }
      yield _mk(
        type: 'short_answer',
        question: 'In your own words, what is ${f.term}?',
        answer: _cap(answer),
        support: f.sentence,
        section: f.section,
      );
    }
  }

  // ---- HARD ----

  String? _otherSentenceWith(String term, String exclude) {
    for (final u in _shuffled(units)) {
      if (u.text == exclude || u.text.length < 40 || u.text.length > 240) continue;
      if (_words(u.text).length < 7) continue;
      if (_findWord(u.text, term).isEmpty) continue;
      if (_defRe.hasMatch(u.text) && _norm(u.text).startsWith(_norm(term))) continue;
      return u.text;
    }
    return null;
  }

  Iterable<Map<String, dynamic>?> _twoClue() sync* {
    for (final f in _shuffled(facts.where((f) => f.kind == 'def' && f.short != null))) {
      final other = _otherSentenceWith(f.term, f.sentence);
      if (other == null) {
        yield null;
        continue;
      }
      final m1 = _ensurePeriod(_cap(_maskTerm(f.short!, f.term, 'this concept')));
      final m2 = _ensurePeriod(_cap(_maskTerm(other, f.term, 'this concept')));
      final tn = _norm(f.term);
      if (_norm(m1).contains(tn) || _norm(m2).contains(tn)) {
        yield null;
        continue;
      }
      final wrong = _pickTerms(f, 3, avoidIn: [other]);
      if (wrong.length < 3) {
        yield null;
        continue;
      }
      yield _mk(
        type: 'mcq',
        question: 'Two statements from the source describe the same concept.\n\n1. $m1\n2. $m2\n\nWhich concept is being described?',
        answer: _cap(f.term),
        options: [_cap(f.term), ...wrong.map(_cap)],
        support: f.sentence,
        section: f.section,
        explanation: 'Both statements are about ${f.term}. ${_expl(f.sentence, f.section)}',
      );
    }
  }

  Iterable<Map<String, dynamic>?> _notSupported() sync* {
    final bySection = <String, List<_Fact>>{};
    for (final f in facts.where((f) => (f.kind == 'def' || f.kind == 'rel') && f.short != null)) {
      bySection.putIfAbsent(f.section, () => <_Fact>[]).add(f);
    }
    for (final sec in _shuffled(bySection.keys)) {
      final group = bySection[sec]!;
      if (group.length < 3) continue;
      final picks = _shuffled(group).take(3).toList();
      final base = picks.first;
      final fake = _falseStatement(base, sameSection: false);
      if (fake == null) {
        yield null;
        continue;
      }
      final trueOnes = [for (final p in picks) _ensurePeriod(_stmt(p))];
      final falseOne = _ensurePeriod(fake);
      final topic = sec.isEmpty ? 'the document' : '“$sec”';
      yield _mk(
        type: 'mcq',
        question: 'Which of these statements about $topic is NOT supported by the source?',
        answer: falseOne,
        options: [falseOne, ...trueOnes],
        support: base.sentence,
        section: sec,
        negated: true,
        needsOptions: true,
        explanation: 'The other three statements appear in the source. This one was altered; the source says: “${base.sentence}”',
      );
    }
  }

  Iterable<Map<String, dynamic>?> _sharedSubject() sync* {
    for (final f in _shuffled(facts.where((f) => (f.kind == 'def' || f.kind == 'rel') && f.short != null))) {
      final fSet = _wordSet(f.short!);
      final same = _shuffled(facts.where((g) =>
          !identical(g, f) &&
          (g.kind == 'def' || g.kind == 'rel') &&
          g.short != null &&
          g.section == f.section &&
          g.term.toLowerCase() != f.term.toLowerCase() &&
          _jaccard(_wordSet(g.short!), fSet) < 0.3 &&
          _contradictionSafe(f.term, g.short!)));
      final wrong = <String>[];
      for (final g in same) {
        final stmt = _ensurePeriod(_stmt(f, detail: g.short));
        if (normSource.contains(_norm(stmt)) || wrong.contains(stmt)) continue;
        wrong.add(stmt);
        if (wrong.length >= 3) break;
      }
      if (wrong.length < 3) {
        yield null;
        continue;
      }
      final right = _ensurePeriod(_stmt(f));
      yield _mk(
        type: 'mcq',
        question: 'Which statement about ${f.term} is correct according to the source?',
        answer: right,
        options: [right, ...wrong],
        support: f.sentence,
        section: f.section,
        needsOptions: true,
      );
    }
  }

  Iterable<Map<String, dynamic>?> _reasonShort() sync* {
    for (final f in _shuffled(facts.where((f) => f.kind == 'cause' && f.detail.length <= 250))) {
      yield _mk(
        type: 'short_answer',
        question: 'Explain why this is the case, according to the source:\n\n“${_cap(f.term)}.”',
        answer: _cap(f.detail),
        support: f.sentence,
        section: f.section,
      );
    }
  }
}
