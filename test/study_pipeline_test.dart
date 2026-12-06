import 'dart:io';
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tracify/services/document_study_service.dart';
import 'package:tracify/services/store.dart';
import 'package:tracify/widgets/quiz_runner.dart';

const _doc = '''
## Photosynthesis
Photosynthesis is the process by which plants convert light energy into chemical energy stored in glucose. Chlorophyll is the green pigment that absorbs light energy inside the chloroplast. Light energy drives the reactions in the thylakoid membranes of every chloroplast. Carbon dioxide enters the leaf through stomata, which are tiny pores on the leaf surface. Plants close their stomata in hot weather because open pores lose too much water. The Calvin cycle uses carbon dioxide to build glucose molecules in the stroma. Photosynthesis produces oxygen as a by-product of splitting water molecules.

## Cellular respiration
Cellular respiration is the process by which cells release energy from glucose using oxygen. Mitochondria are the organelles where most cellular respiration takes place. Glycolysis is the first stage of respiration and occurs in the cytoplasm of the cell. The Krebs cycle requires pyruvate from glycolysis to continue releasing stored energy. Respiration produces carbon dioxide and water as waste products in animals and plants. Aerobic respiration yields about 36 ATP molecules for each glucose molecule that is fully broken down. Adenosine Triphosphate (ATP) is the molecule that cells use to power most of their activities.

## Ecosystems
An ecosystem is a community of living organisms interacting with their physical environment. Producers are organisms that make their own food using light energy from the sun. Consumers are organisms that obtain energy by feeding on other organisms in the food chain. Decomposers are organisms that break down dead material and return nutrients to the soil. Deforestation leads to loss of habitat for many species living in the forest ecosystem. Overfishing reduces the number of predators in marine food chains over many years. A food web is a network of connected food chains within one ecosystem. Energy flow through a food chain decreases by about 90% at each trophic level of the pyramid.
''';

void main() {
  group('text handling', () {
    test('summary keeps real sentences and accented letters', () async {
      const text = 'Le résumé de José décrit la naïveté du café. '
          'Dr. Smith measured 3.5 mm of growth, e.g. in the first leaf. '
          'The cell is the basic unit of life and all organisms are made of cells. '
          'Mitochondria produce energy for the cell through respiration. '
          'Plants make food by photosynthesis in their green leaves. '
          'Water moves through the plant from the roots to the leaves. '
          'Animals depend on plants for food and for the oxygen they breathe. '
          'Ecosystems contain producers, consumers and decomposers working together.';
      final s = await DocumentStudyService.summarize(text, maxSentences: 3);
      for (final sentence in s.split(RegExp(r'(?<=[.!?])\s+'))) {
        expect(text.contains(sentence.trim()) || sentence.trim().isEmpty, isTrue,
            reason: 'summary sentence must exist verbatim in the source: $sentence');
      }
      expect(s.contains('\uFFFD'), isFalse);
    });
  });

  group('study set generation', () {
    for (final d in ['Easy', 'Medium', 'Hard']) {
      test('$d questions are valid, unique and supported', () async {
        final set = await DocumentStudyService.generateStudySet(_doc, count: 10, difficulty: d, seed: 7);
        expect(set.questions, isNotEmpty, reason: set.notice);
        final seen = <String>{};
        for (final q in set.questions) {
          expect(seen.add('${q['question']}'), isTrue, reason: 'duplicate question');
          expect('${q['question']}'.contains('Write the key point'), isFalse);
          expect(RegExp(r'_{2,}').allMatches('${q['question']}').every((m) => m[0]!.length == 5), isTrue);
          final opts = q['options'];
          if (opts is List) {
            final lower = opts.map((e) => '$e'.toLowerCase()).toList();
            expect(lower.toSet().length, lower.length, reason: 'duplicate options');
            expect(opts.contains(q['answer']), isTrue);
          }
        }
      });
    }

    test('difficulty changes the kinds of questions, not just labels', () async {
      Future<Set<String>> kinds(String d) async {
        final set = await DocumentStudyService.generateStudySet(_doc, count: 12, difficulty: d, seed: 3);
        return set.questions.map((q) => '${q['question']}'.split('\n').first).toSet();
      }
      final easy = await kinds('Easy');
      final hard = await kinds('Hard');
      expect(easy.intersection(hard), isEmpty);
    });

    test('correct answers are not always in the same position', () async {
      final set = await DocumentStudyService.generateStudySet(_doc, count: 20, difficulty: 'Medium', seed: 11);
      final positions = <int>{};
      for (final q in set.questions) {
        final o = q['options'];
        if (o is List && o.length >= 3) positions.add(o.indexOf(q['answer']));
      }
      expect(positions.length, greaterThan(1));
    });

    test('too little material gives a notice, not invented questions', () async {
      final set = await DocumentStudyService.generateStudySet(
          'The weather was nice today. We went for a walk in the park and saw some ducks.',
          count: 10, difficulty: 'Hard');
      expect(set.questions, isEmpty);
      expect(set.notice, isNotNull);
    });
  });

  group('PowerPoint import', () {
    test('reads slides in presentation order, tables, and flags picture-only slides', () async {
      String slide(String body) =>
          '<p:sld xmlns:a="a" xmlns:p="p"><p:cSld><p:spTree>$body</p:spTree></p:cSld></p:sld>';
      String title(String t) =>
          '<p:sp><p:nvSpPr><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr><p:txBody><a:p><a:r><a:t>$t</a:t></a:r></a:p></p:txBody></p:sp>';
      String bullets(List<String> ts) =>
          '<p:sp><p:nvSpPr><p:nvPr><p:ph idx="1"/></p:nvPr></p:nvSpPr><p:txBody>${ts.map((t) => '<a:p><a:r><a:t>Hel</a:t></a:r><a:r><a:t>$t</a:t></a:r></a:p>').join()}</p:txBody></p:sp>';
      final files = <String, String>{
        'ppt/presentation.xml':
            '<p:presentation xmlns:r="r"><p:sldIdLst><p:sldId id="256" r:id="rId2"/><p:sldId id="257" r:id="rId1"/><p:sldId id="258" r:id="rId3"/></p:sldIdLst></p:presentation>',
        'ppt/_rels/presentation.xml.rels':
            '<Relationships><Relationship Id="rId1" Type="t" Target="slides/slide1.xml"/><Relationship Id="rId2" Type="t" Target="slides/slide2.xml"/><Relationship Id="rId3" Type="t" Target="slides/slide3.xml"/></Relationships>',
        // slide2 is FIRST in the deck even though its file number is higher
        'ppt/slides/slide2.xml': slide(title('Introduction') + bullets(['lo world &amp; more text for the intro slide'])),
        'ppt/slides/slide1.xml': slide(title('Cells') +
            '<a:tbl><a:tr><a:tc><a:txBody><a:p><a:r><a:t>Organelle</a:t></a:r></a:p></a:txBody></a:tc><a:tc><a:txBody><a:p><a:r><a:t>Job</a:t></a:r></a:p></a:txBody></a:tc></a:tr></a:tbl>'),
        'ppt/slides/slide3.xml': slide('<p:pic/>'),
      };
      final archive = Archive();
      files.forEach((name, content) {
        final bytes = utf8.encode(content);
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
      });
      final dir = Directory.systemTemp.createTempSync('tracify_pptx');
      final f = File('${dir.path}/deck.pptx')..writeAsBytesSync(ZipEncoder().encode(archive));
      final doc = await DocumentStudyService.extractDocument(f.path);
      expect(doc.text.indexOf('Introduction'), lessThan(doc.text.indexOf('Cells')));
      expect(doc.notices.any((n) => n.contains('only pictures')), isTrue);
      dir.deleteSync(recursive: true);
    });

    test('corrupted and unsupported files give clear errors', () async {
      final dir = Directory.systemTemp.createTempSync('tracify_bad');
      final bad = File('${dir.path}/broken.pptx')..writeAsBytesSync([1, 2, 3, 4, 5]);
      expect(() => DocumentStudyService.extractDocument(bad.path), throwsA(isA<DocumentStudyException>()));
      final old = File('${dir.path}/old.ppt')..writeAsBytesSync([1, 2, 3]);
      expect(() => DocumentStudyService.extractDocument(old.path), throwsA(isA<DocumentStudyException>()));
      final empty = File('${dir.path}/empty.txt')..writeAsBytesSync([]);
      expect(() => DocumentStudyService.extractDocument(empty.path), throwsA(isA<DocumentStudyException>()));
      dir.deleteSync(recursive: true);
    });
  });

  group('statistics history', () {
    test('deleting a completed task keeps its completion record', () async {
      SharedPreferences.setMockInitialValues({});
      await Store.saveList(Store.kTasks, [
        {'id': 1, 'title': 'Essay', 'isDone': true, 'doneAt': DateTime.now().toIso8601String(), 'time': DateTime.now().toIso8601String()},
      ]);
      await Store.recordCompletion(1, 'Essay', DateTime.now());
      expect((await StatsData.load()).tasksDone, 1);
      await Store.saveList(Store.kTasks, []); // the user deletes the task
      final after = await StatsData.load();
      expect(after.tasksDone, 1);
      expect(after.doneThisWeek, 1);
    });

    test('un-checking a task removes only that completion', () async {
      SharedPreferences.setMockInitialValues({});
      await Store.recordCompletion(1, 'A', DateTime.now());
      await Store.recordCompletion(2, 'B', DateTime.now());
      await Store.removeCompletion(1);
      expect((await StatsData.load()).tasksDone, 1);
    });

    test('migration seeds the log from tasks already done', () async {
      SharedPreferences.setMockInitialValues({});
      await Store.saveList(Store.kTasks, [
        {'id': 5, 'title': 'Old', 'isDone': true, 'doneAt': DateTime.now().toIso8601String()},
      ]);
      await Store.migrate();
      await Store.saveList(Store.kTasks, []);
      expect((await StatsData.load()).tasksDone, 1);
    });
  });

  group('quiz engine', () {
    QuizItem mcq() => QuizItem(type: 'mcq', question: 'Q?', answer: 'B', options: ['A', 'B', 'C']);

    test('one submission per question', () {
      final e = QuizEngine([mcq(), mcq()]);
      expect(e.submit('A'), isFalse);
      expect(e.submit('B'), isNull); // second try ignored
      expect(e.score, 0);
    });

    test('feedback state survives until next and resets on retry', () {
      final e = QuizEngine([mcq()]);
      e.submit('B');
      expect(e.current.correct, isTrue);
      e.next();
      expect(e.finished, isTrue);
      e.reset();
      expect(e.current.answered, isFalse);
    });

    test('short answers are graded by key words', () {
      final item = QuizItem(
          type: 'short_answer', question: 'q', answer: 'The process by which plants convert light energy into chemical energy');
      expect(QuizEngine.evaluate(item, 'plants convert light energy to chemical energy'), isTrue);
      expect(QuizEngine.evaluate(item, 'a kind of animal'), isFalse);
    });
  });
}
