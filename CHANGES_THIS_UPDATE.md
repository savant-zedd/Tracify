# Tracify update — what changed and where it goes

Copy the files in this folder over the same paths in your project (`lib/...`, `test/...`).
No new packages and no pubspec changes (uses `archive`, `syncfusion_flutter_pdf`, `shared_preferences` already in the project).
Storage stays in shared_preferences (this project has no SQL database), so "migration" = `Store.migrate()`.

NEW   lib/widgets/quiz_runner.dart            shared QuizItem / QuizEngine / AnswerFeedbackBanner / QuizRunner
NEW   test/study_pipeline_test.dart           tests (NOT RUN — see below)
EDIT  lib/services/store.dart                 completion_log key, recordCompletion/removeCompletion/migrate, StatsData reads the log
EDIT  lib/screens/homework_screen.dart        toggleTaskById writes/removes the completion record
EDIT  lib/services/backup_service.dart        completion_log included in backup/restore
EDIT  lib/main.dart                           runs Store.migrate() at startup
EDIT  lib/services/document_study_service.dart rewritten: extraction (PDF/DOCX/PPTX/text), cleaning, summary, generator
EDIT  lib/screens/document_study_screen.dart  uses QuizRunner, flashcard review with known/needs-review, deduped save
EDIT  lib/screens/quiz_screen.dart            uses QuizRunner (Subject Reviewer / Quick Quiz / Flashcards entry points)
EDIT  lib/screens/reviewer_screen.dart        extractDocument + notices, summaryVersion so old corrupted summaries are regenerated

Removed: the unused `_questionEditor` in document_study_screen.dart (nothing called it).
Not supported: .ppt (binary format). Importing one shows how to re-save as .pptx.
