# Thematic Analysis for macOS

A native, local-first macOS application for organizing interview transcripts,
coding qualitative data, developing hierarchical themes, and comparing findings
across participants.
The interface can be switched between English and Turkish from Settings.

## Highlights

- Manage multiple research projects, interviews, and participant profiles.
- Import and edit XLSX, CSV, and TSV transcripts in a spreadsheet-style table.
- Transcribe audio with timestamps and speaker diarization through OpenAI's
  `gpt-4o-transcribe-diarize` model.
- Resize columns, merge consecutive rows, delete rows, and export transcripts to Excel.
- Assign multiple theme paths of unlimited depth to the same excerpt.
- Search, filter, review, and export coded excerpts.
- Explore a collapsible theme map with linked evidence and analytic notes.
- Compare cases using dominance, content analysis, Miles–Huberman,
  participant prevalence, and Framework Matrix views.
- Ask an evidence-linked AI analysis assistant questions using method-neutral,
  reflexive, codebook, framework, or coding-reliability profiles. Responses
  retain model and prompt provenance, reject unknown evidence IDs, and can be
  saved as Markdown memos with an audit trail.
- Define a project analysis brief, data scope, theme or interview focus, and
  surrounding transcript context from the dedicated Context workspace.
- Continue from clickable follow-up questions and record each AI response as
  accepted, needing revision, or rejected without converting it into a human
  analytic decision automatically.
- Create and restore complete project backups.

## Latest update — December 9, 2026

The public macOS app now includes the coding and theme-management improvements
from the current desktop version:

- Edit transcript rows directly from the coding workspace, with smoother typing
  and corrected row sizing so edited text remains fully visible.
- Keep the last transcript position for each interview when filtering or returning
  to the workspace, with faster native table scrolling and reliable row selection.
- Rename, move, reorder, and delete themes from the Theme List. Deletion asks for
  confirmation, and the Theme Map follows the same hierarchy and ordering.
- See all themes assigned across selected rows, including partial assignments.
- Write long analytic notes in a multiline editor that grows with the text.
- Play attached interview audio and seek to a transcript row's timestamp.
- Explore participant theme maps, update participant details, duplicate or delete
  participants, and rename the active project.

The public app retains its existing application identity, storage locations,
English/Turkish interface, and synthetic demo. No private research data or
research-specific default theme catalog is bundled.

Analytic notes are included in coded-excerpt CSV exports and full project ZIP
backups. The transcript-only Excel export contains transcript fields, not notes.

## AI-assisted analysis, with researcher control

Analysis Assistant is an evidence-linked workspace for thinking with the data,
not an autonomous finding generator. The researcher remains responsible for
interpretation and can see how each response was produced and what evidence it
uses.

- Start method-neutral with **Talk with the data**, or apply reflexive thematic
  analysis, codebook, Framework, or coding-reliability guidance when the study
  calls for it.
- Define the research question, theoretical or epistemological approach,
  researcher positionality, unit of analysis, exclusions, data scope, and
  surrounding transcript context in the editable **Context** workspace.
- Open verified evidence links directly in the source transcript. Evidence IDs
  not present in the supplied project context are rejected rather than shown as
  citations.
- Continue the analysis from clickable follow-up questions while retaining the
  model, method profile, and prompt-version provenance for each response.
- Mark an output as accepted, needing revision, or rejected, then save reviewed
  responses as Markdown memos. An AI response never becomes a researcher
  decision automatically.

![Analysis Assistant with evidence-linked interpretation, follow-up questions, provenance, review status, and memo controls](docs/screenshots/ai-assistant.png)

The screenshot uses the repository's synthetic demo project. It contains no
real participant, transcript, or project information.

## Built-in demo

The project library includes an editable **Demo — AI-Assisted Work** project
made entirely from synthetic data. It contains one short interview, five coded
excerpts, and an eleven-node hierarchy with themes, subthemes, and third-level
themes. Regular new projects still start completely empty.

## Screenshots

### Project library

![Project library](docs/screenshots/project-library.png)

### Coding workspace

![Coding workspace](docs/screenshots/coding-workspace.png)

### Theme map

![Theme map](docs/screenshots/theme-map.png)

## Privacy

The application is designed to keep research data under the user's control:

- Projects and imported transcripts are stored locally on the Mac.
- Audio is sent to OpenAI only when the user explicitly starts transcription.
- Project themes, coded excerpts, memos, and explicitly attached files are sent
  to OpenAI only when the user submits a question to the analysis assistant.
- The OpenAI API key is stored in the macOS Keychain and is not included in
  projects, backups, logs, or this repository.
- This repository contains only synthetic sample content. It does not include
  interview recordings, research transcripts, participant details, API keys,
  or other personal data.

Researchers remain responsible for informed consent, lawful processing,
de-identification, secure storage, and any institutional requirements that
apply to their data.

## Requirements

- macOS 14 or later
- Swift 6 toolchain
- An OpenAI API key only when audio transcription or the analysis assistant is used

## Build and run

```sh
./script/build_and_run.sh
```

The script builds the Swift package, stages a native `.app` bundle under
`dist/`, and launches it.

Run the test suite with:

```sh
swift test
```

## Web version

The browser version lives in `web/`. It is a TypeScript/React client using the
same JSON project schema as the native application. Projects are stored as
independent, versioned IndexedDB records and can open native JSON/ZIP backups.
It includes transcript import, speaker mapping, multi-theme coding and memos,
data-derived analytics, an evidence-linked theme map, XLSX export, dark
appearance, and responsive layouts.

```sh
cd web
npm install
npm run dev
```

On macOS, the local web gateway can use the OpenAI API key saved by the native
app. On other hosts, start it with `OPENAI_API_KEY` set in the server
environment. The browser never receives the key. Run all web checks with
`npm run check`.

The local-first architecture and credential boundary are documented in
[`web/docs/ADR-001-local-first-web.md`](web/docs/ADR-001-local-first-web.md).

## Language

Open **Settings → Language** and choose **English** or **Türkçe**. Existing
participant names, transcript text, project names, and researcher-authored
theme names remain unchanged because they are research data rather than
interface copy.

## Data files

The application stores its project library in the user's Application Support
directory. Project backups are portable ZIP or JSON artifacts that can be
opened from the project library.

## Contributing

Issues and pull requests are welcome. Please use synthetic or fully
de-identified data in bug reports, fixtures, screenshots, and tests.

## License

This project is available under the [MIT License](LICENSE). You may use,
modify, distribute, and include it in private or commercial projects under the
license terms.
