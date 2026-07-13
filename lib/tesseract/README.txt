Optional local library: Tesseract.js (OCR)
============================================

Purpose
-------
When present, this library allows the application to perform OCR on
uploaded images (scanned documents, photographs of documents) directly in
the browser. It is entirely optional. If these files are absent, image
uploads are marked "Manual review required" and the underwriter can paste
the transcribed text manually in Step: Upload Documents.

What to place here
-------------------
Copy a Tesseract.js distribution into this folder, including:

  tesseract.min.js
  worker.min.js (or the worker file referenced by your Tesseract.js build)
  the language traineddata files you need (eng.traineddata,
  chi_sim.traineddata, etc.), typically in a "lang-data" or "tessdata"
  subfolder as documented by the Tesseract.js release you use.

The application loads lib/tesseract/tesseract.min.js automatically via a
<script> tag in index.html and requests English + Simplified Chinese
recognition (eng+chi_sim) by default. No configuration or build step is
required beyond placing the files.

Notes
-----
- No internet connection is required at runtime. Obtain the files once,
  in advance, from your own trusted software distribution channel, and
  copy them into this folder before deploying the application folder to
  the offline environment.
- OCR of large or numerous images can be slow on typical office hardware;
  the manual-entry fallback remains available at all times as an
  alternative.
