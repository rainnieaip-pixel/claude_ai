Optional local library: PDF.js
================================

Purpose
-------
When present, this library allows the application to extract text from
text-based PDF documents directly in the browser. It is entirely optional.
If these files are absent, PDF uploads are marked "Manual review required"
and the underwriter can paste the extracted text manually in Step: Upload
Documents.

What to place here
-------------------
Copy the following two files from a PDF.js release build into this folder:

  pdf.min.js
  pdf.worker.min.js

The application loads lib/pdfjs/pdf.min.js automatically via a <script> tag
in index.html. No configuration or build step is required.

Notes
-----
- No internet connection is required at runtime. Obtain the files once,
  in advance, from your own trusted software distribution channel, and
  copy them into this folder before deploying the application folder to
  the offline environment.
- This application does not download, fetch, or phone home for these
  files. A missing file simply results in a 404 that is ignored, and the
  app continues to operate in manual-entry mode for PDFs.
