# Super Underwriter Offline AI

China Banking Credit Risk Analysis Platform - a portable, offline HTML
application that helps bank underwriters organize evidence and structure a
credit risk assessment for corporate, financial institution, NBFI, SME,
trade finance, project finance, real estate, manufacturing, cross-border,
and other commercial borrowers.

## Operating constraints

This application is built to run inside a locked-down bank environment:

- No internet connection, no cloud AI, no external API calls
- No software installation, no backend server, no database
- No npm / Python / Docker requirement
- Opens as a local HTML file, or via the included launcher
- Optional local library files (PDF.js, Tesseract.js) may be placed in
  the `lib/` folder for enhanced PDF/OCR extraction
- All state lives in browser memory for the session only; closing or
  clearing the browser session discards all uploaded documents and
  analysis

## Launching

**Option 1 - double-click `index.html`.** Works fully for text, HTML, CSV,
and JSON documents, and for manual entry of any other content. PDF text
extraction and image OCR require a local web server (browsers restrict
`fetch()` of local library files under `file://`).

**Option 2 - run `run_http_with_finrobot.bat`** (Windows). This:
1. Starts `finrobot\finrobot.exe` on `127.0.0.1:8765` if that optional
   executable is present.
2. Starts a static file server for this folder on `127.0.0.1:43127`,
   implemented in `server.ps1` using only the built-in .NET
   `HttpListener` (no Python/Node/Docker required).
3. Opens the application in your default browser.

Both the FinRobot process and the static server bind only to
`127.0.0.1` (localhost) and are not reachable from other machines.

## Enabling optional PDF / OCR extraction

Place vendor library files under:

- `lib/pdfjs/pdf.min.js` and `pdf.worker.min.js` - see `lib/pdfjs/README.txt`
- `lib/tesseract/tesseract.min.js` (+ language data) - see `lib/tesseract/README.txt`

These are optional. Without them, PDFs and images are flagged for manual
review and the underwriter can paste extracted text directly into the
upload table.

## Workflow

1. **Upload Documents** - drag/drop or select files. The case starts
   completely empty; no demonstration data is ever inserted.
2. **Execute Upload Data** - extracts and cleans text from every source,
   detects English / Chinese / Thai content, and builds a session-only
   evidence package.
3. **Step 01 Data Extraction** - identifies borrower, case ID, facility
   amount, review type, languages, and evidence anchors. Unidentified
   fields are shown explicitly rather than guessed.
4. **Step 02 Historical Data Load** - looks for prior reviews/statements;
   shows "unavailable" rather than fabricating history.
5. **Step 03 AI Company Introduction** - evidence on operations,
   ownership, products, markets, shareholders, industry, success
   factors, entry barriers, competitive position, business cycle.
6. **Step 04 AI Financial Summary** - evidence on revenue, profit,
   EBITDA, leverage, DSCR, liquidity, cash flow, NPLs, margins, capital
   adequacy, audit status, and supporting proof.
7. **Step 05 AI Risk Analysis** - detects default/overdue/impairment/
   litigation/covenant-breach language and reviews collateral,
   guarantees, covenants, tenor, and facility structure. Absence of risk
   language is flagged for manual review, never treated as low risk.
8. **Step 06 AI Challenge** - evidence- and gap-driven questions the
   underwriter answers, with editable evidence references and follow-up
   actions. Skippable.
9. **Step 07 AI Recommendation** - summarizes coverage, financial
   signals, risk flags, and evidence anchors, and lists required analysis
   areas. It never selects approval, conditional approval, escalation, or
   decline - that judgment remains with the authorized underwriter.
10. **Step 08 Audit and Export** - full session audit log, Print/Save as
    PDF for a formal report, and Export Evidence JSON for a machine-
    readable package.

## Files

```
index.html                    Application shell and all step panels
css/styles.css                 Styling, including print stylesheet
js/audit.js                    In-memory session audit log
js/extraction.js               File reading, HTML sanitization, language
                                detection, optional PDF.js / Tesseract.js
js/engine.js                   Rule-based evidence extraction engine
js/app.js                      State, navigation, rendering, export
run_http_with_finrobot.bat     Optional Windows launcher
server.ps1                     Minimal localhost static file server
lib/pdfjs/, lib/tesseract/     Optional vendor library drop-in folders
finrobot/                       Optional local FinRobot executable folder
```
