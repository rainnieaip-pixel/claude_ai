/* Document extraction: text/HTML direct read, optional local PDF.js / Tesseract.js,
   manual fallback for everything else. No network access is ever used. */
const Extraction = (function () {

  const TEXT_EXT = ["txt", "csv", "json", "md", "log"];
  const HTML_EXT = ["html", "htm"];
  const PDF_EXT = ["pdf"];
  const IMAGE_EXT = ["png", "jpg", "jpeg", "bmp", "tif", "tiff", "gif"];

  function extOf(filename) {
    const parts = filename.split(".");
    return parts.length > 1 ? parts.pop().toLowerCase() : "";
  }

  function classify(filename) {
    const ext = extOf(filename);
    if (TEXT_EXT.includes(ext)) return "text";
    if (HTML_EXT.includes(ext)) return "html";
    if (PDF_EXT.includes(ext)) return "pdf";
    if (IMAGE_EXT.includes(ext)) return "image";
    return "unsupported";
  }

  function readAsText(file) {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(reader.result);
      reader.onerror = () => reject(reader.error);
      reader.readAsText(file);
    });
  }

  function readAsArrayBuffer(file) {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(reader.result);
      reader.onerror = () => reject(reader.error);
      reader.readAsArrayBuffer(file);
    });
  }

  function readAsDataURL(file) {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(reader.result);
      reader.onerror = () => reject(reader.error);
      reader.readAsDataURL(file);
    });
  }

  /* Removes script, style, template and embedded SVG content, returns plain text. */
  function sanitizeHtml(rawHtml) {
    const doc = new DOMParser().parseFromString(rawHtml, "text/html");
    doc.querySelectorAll("script, style, template, svg").forEach(el => el.remove());
    return (doc.body ? doc.body.textContent : doc.documentElement.textContent || "")
      .replace(/[ \t]+/g, " ")
      .replace(/\n{3,}/g, "\n\n")
      .trim();
  }

  function detectLanguages(text) {
    const langs = [];
    const hasChinese = /[一-鿿]/.test(text);
    const hasThai = /[฀-๿]/.test(text);
    const hasEnglish = /[A-Za-z]{3,}/.test(text);
    if (hasEnglish) langs.push("English");
    if (hasChinese) langs.push("Chinese");
    if (hasThai) langs.push("Thai");
    return langs;
  }

  async function extractPdf(file) {
    if (typeof pdfjsLib === "undefined") {
      return { ok: false, reason: "PDF.js not found locally" };
    }
    try {
      const buf = await readAsArrayBuffer(file);
      const pdf = await pdfjsLib.getDocument({ data: buf }).promise;
      let text = "";
      for (let p = 1; p <= pdf.numPages; p++) {
        const page = await pdf.getPage(p);
        const content = await page.getTextContent();
        text += content.items.map(it => it.str).join(" ") + "\n\n";
      }
      return { ok: true, text: text.trim() };
    } catch (err) {
      return { ok: false, reason: "PDF extraction failed: " + err.message };
    }
  }

  async function extractImage(file, onProgress) {
    if (typeof Tesseract === "undefined") {
      return { ok: false, reason: "Tesseract.js not found locally" };
    }
    try {
      const result = await Tesseract.recognize(file, "eng+chi_sim", {
        logger: m => { if (onProgress) onProgress(m); }
      });
      return { ok: true, text: (result.data && result.data.text || "").trim() };
    } catch (err) {
      return { ok: false, reason: "OCR failed: " + err.message };
    }
  }

  /* Processes a single file record in place. record: {id, file, name, size, type, status, text, language} */
  async function process(record, onProgress) {
    try {
      if (record.type === "text") {
        const raw = await readAsText(record.file);
        record.text = raw.trim();
        record.status = "Extracted";
      } else if (record.type === "html") {
        const raw = await readAsText(record.file);
        record.text = sanitizeHtml(raw);
        record.status = "Extracted (sanitized)";
      } else if (record.type === "pdf") {
        const res = await extractPdf(record.file);
        if (res.ok && res.text) {
          record.text = res.text;
          record.status = "Extracted (PDF.js)";
        } else if (res.ok) {
          record.text = "";
          record.status = "No extractable text - manual review required";
        } else {
          record.text = "";
          record.status = "Manual review required (" + res.reason + ")";
          record.needsManual = true;
        }
      } else if (record.type === "image") {
        const res = await extractImage(record.file, onProgress);
        if (res.ok) {
          record.text = res.text;
          record.status = "Extracted (OCR)";
        } else {
          record.text = "";
          record.status = "Manual review required (" + res.reason + ")";
          record.needsManual = true;
        }
      } else {
        record.text = "";
        record.status = "Unsupported format - manual review required";
        record.needsManual = true;
      }
    } catch (err) {
      record.text = "";
      record.status = "Extraction error: " + err.message;
      record.needsManual = true;
    }
    record.language = detectLanguages(record.text || "");
    return record;
  }

  return { classify, process, sanitizeHtml, detectLanguages };
})();
