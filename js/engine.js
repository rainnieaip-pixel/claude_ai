/* Rule-based, offline credit analysis engine. Every output is anchored to a
   matching sentence from uploaded evidence. Nothing is invented: absence of
   a match always renders as "not identified" / "no evidence found", never
   as a fabricated value or an assumed low-risk conclusion. */
const Engine = (function () {

  function splitSentences(text) {
    const lines = text.replace(/\r\n/g, "\n").split(/\n+/);
    const out = [];
    lines.forEach(line => {
      const trimmed = line.trim();
      if (!trimmed) return;
      let parts;
      try {
        parts = trimmed.split(/(?<=[.!?;。!?])\s+/);
      } catch (e) {
        parts = trimmed.split(/([.!?;。!?])\s+/);
      }
      parts.forEach(p => {
        const s = (p || "").trim();
        if (s.length > 3) out.push(s);
      });
    });
    return out;
  }

  /* Builds a flat, searchable sentence index across all evidence sources. */
  function buildSentenceIndex(sources) {
    const index = [];
    sources.forEach(src => {
      if (!src.text) return;
      splitSentences(src.text).forEach(sentence => {
        index.push({ sentence, sourceId: src.id, sourceName: src.name });
      });
    });
    return index;
  }

  function findByPatterns(index, patterns, limit) {
    const found = [];
    const seen = new Set();
    for (const item of index) {
      for (const re of patterns) {
        if (re.test(item.sentence)) {
          const key = item.sourceId + "::" + item.sentence;
          if (!seen.has(key)) {
            seen.add(key);
            found.push(item);
          }
          break;
        }
      }
      if (limit && found.length >= limit) break;
    }
    return found;
  }

  function findFirstField(index, fieldPatterns) {
    for (const item of index) {
      for (const re of fieldPatterns) {
        const m = item.sentence.match(re);
        if (m && m[1]) {
          return { value: m[1].trim(), sourceName: item.sourceName, sentence: item.sentence };
        }
      }
    }
    return null;
  }

  /* ---------------- Step 01: Data Extraction ---------------- */
  function runStep01(index) {
    const borrower = findFirstField(index, [
      /(?:borrower|customer name|company name|applicant|counterparty|client name)\s*[:\-]\s*([^\n\r,;]{2,80})/i
    ]);
    const caseId = findFirstField(index, [
      /(?:case\s*id|case\s*no\.?|application\s*no\.?|reference\s*no\.?|facility\s*id)\s*[:\-]\s*([A-Za-z0-9\-\/]{2,40})/i
    ]);
    const facilityAmount = findFirstField(index, [
      /(?:facility amount|loan amount|credit limit|amount requested|principal amount)\s*(?:of)?\s*[:\-]?\s*((?:USD|RMB|CNY|HKD|EUR|GBP|THB|JPY)?\s?\$?\s?[\d,]+(?:\.\d+)?\s?(?:million|billion|mn|bn)?)/i,
      /\b((?:USD|RMB|CNY|HKD|EUR|GBP|THB|JPY)\s?\$?\s?[\d,]{4,}(?:\.\d+)?\s?(?:million|billion|mn|bn)?)\b/i
    ]);

    const reviewTypeRules = [
      { label: "New Facility / Credit Initiation", re: /new facility|new application|credit initiation|new relationship/i },
      { label: "Annual Review", re: /annual review/i },
      { label: "Renewal / Extension", re: /\brenewal\b|\bextension of facilit/i },
      { label: "Restructuring / Workout", re: /restructuring|work-?out/i },
      { label: "Periodic Monitoring Review", re: /periodic review|monitoring review|interim review/i }
    ];
    let reviewType = null;
    for (const rule of reviewTypeRules) {
      const hit = index.find(item => rule.re.test(item.sentence));
      if (hit) { reviewType = { value: rule.label, sourceName: hit.sourceName, sentence: hit.sentence }; break; }
    }

    const allLangs = new Set();
    index.forEach(item => Extraction.detectLanguages(item.sentence).forEach(l => allLangs.add(l)));

    return {
      borrower, caseId, facilityAmount, reviewType,
      languages: Array.from(allLangs),
      evidenceAnchorCount: index.length
    };
  }

  /* ---------------- Step 02: Historical Data Load ---------------- */
  function runStep02(index) {
    const patterns = [
      /prior review|previous review|last review|earlier review/i,
      /previous credit memo|prior credit memorandum|last year'?s (?:review|assessment)/i,
      /monitoring report|historical (?:financial|statement)s?/i,
      /preceding period|prior[- ]year (?:results|figures|financials)/i
    ];
    const matches = findByPatterns(index, patterns, 30);
    return { available: matches.length > 0, matches };
  }

  /* ---------------- Step 03: Company Introduction ---------------- */
  const COMPANY_CATEGORIES = {
    operations: [/operates|business operations|production capacity|headquartered|established in|principal activities/i],
    ownership: [/shareholder|owned by|parent company|subsidiary of|equity holder|ownership structure/i],
    products: [/products? includ|main products?|product line|services offered|core business/i],
    markets: [/markets? in|exports? to|customer base|market share|end markets?/i],
    shareholders: [/major shareholder|controlling shareholder|beneficial owner|ultimate shareholder/i],
    industry: [/\bindustry\b|\bsector\b/i],
    successFactors: [/competitive advantage|key success factor|core competenc/i],
    barriersToEntry: [/barrier(?:s)? to entry|entry barrier|licensing requirement|regulatory approval required/i],
    competitivePosition: [/market leader|market position|ranked (?:no\.?|number)|top \d+ (?:producer|player|bank)/i],
    businessCycle: [/cyclical|seasonal(?:ity)?|business cycle|economic cycle/i]
  };

  function runStep03(index) {
    const result = {};
    for (const [key, patterns] of Object.entries(COMPANY_CATEGORIES)) {
      result[key] = findByPatterns(index, patterns, 8);
    }
    return result;
  }

  /* ---------------- Step 04: Financial Summary ---------------- */
  const FINANCIAL_CATEGORIES = {
    revenue: [/\brevenue\b|turnover|net sales/i],
    profit: [/net profit|net income|profit after tax/i],
    ebitda: [/\bebitda\b/i],
    leverage: [/leverage|gearing ratio|debt[- ]to[- ]equity|debt\/equity/i],
    dscr: [/\bdscr\b|debt service coverage/i],
    liquidity: [/liquidity|current ratio|quick ratio|working capital/i],
    cashflow: [/cash flow|operating cash flow|free cash flow/i],
    npl: [/\bnpl\b|non-?performing loan|non-?performing asset/i],
    margin: [/gross margin|net margin|operating margin|profit margin/i],
    capitalAdequacy: [/capital adequacy|\bcar\b ratio|tier[- ]1 capital/i]
  };

  function runStep04(index) {
    const result = { categories: {} };
    for (const [key, patterns] of Object.entries(FINANCIAL_CATEGORIES)) {
      result.categories[key] = findByPatterns(index, patterns, 8);
    }

    const auditedHit = index.find(item => /audited financial statement|independently audited/i.test(item.sentence));
    const unauditedHit = index.find(item => /unaudited|management accounts|self-?prepared financials/i.test(item.sentence));
    if (auditedHit) result.auditStatus = { value: "Audited", evidence: auditedHit };
    else if (unauditedHit) result.auditStatus = { value: "Unaudited", evidence: unauditedHit };
    else result.auditStatus = { value: "Not identified", evidence: null };

    result.supportingProof = findByPatterns(index, [
      /\binvoice(?:s)?\b/i, /tax (?:return|filing|receipt)/i, /bank statement/i, /audit report/i, /management account/i
    ], 10);

    result.significantChanges = findByPatterns(index, [
      /increase(?:d)? by \d/i, /decrease(?:d)? by \d/i, /declined? by \d/i, /grew by \d/i, /compared to (?:last|prior) year/i
    ], 10);

    result.sectorComparison = findByPatterns(index, [
      /compared to (?:the )?industry|industry average|peer comparison|versus (?:its )?peers|sector average/i
    ], 10);

    return result;
  }

  /* ---------------- Step 05: Risk Analysis ---------------- */
  const RISK_CATEGORIES = {
    default: [/\bdefault(?:ed)?\b/i],
    overdue: [/overdue|past due|in arrears/i],
    deterioration: [/deteriorat/i],
    impairment: [/impair(?:ed|ment)/i],
    loss: [/\bloss(?:es)?\b/i],
    concentration: [/concentration risk|customer concentration|single obligor/i],
    litigation: [/litigation|lawsuit|legal proceeding/i],
    covenantBreach: [/covenant breach|breach(?:ed)? (?:of|a) covenant/i],
    adverse: [/adverse (?:development|change|event|news)/i]
  };

  const STRUCTURE_CATEGORIES = {
    collateral: [/collateral|secured by|pledge(?:d)?/i],
    guarantee: [/guarantee(?:d)?|guarantor/i],
    covenant: [/covenant/i],
    repaymentTerms: [/repayment (?:term|schedule|structure)/i],
    tenor: [/\btenor\b|maturity date|loan term of/i],
    facilityStructure: [/facility structure|tranche|revolving facility|term loan structure/i]
  };

  function runStep05(index) {
    const flags = {};
    let anyFlag = false;
    for (const [key, patterns] of Object.entries(RISK_CATEGORIES)) {
      const matches = findByPatterns(index, patterns, 8);
      flags[key] = matches;
      if (matches.length) anyFlag = true;
    }
    const structure = {};
    for (const [key, patterns] of Object.entries(STRUCTURE_CATEGORIES)) {
      structure[key] = findByPatterns(index, patterns, 8);
    }
    return { flags, anyFlag, structure };
  }

  /* ---------------- Step 06: Challenge Generation ---------------- */
  function generateChallenges(step02, step03, step04, step05) {
    const challenges = [];
    let n = 0;
    const add = (category, question) => challenges.push({
      id: "c" + (++n), category, question, answer: "", evidenceRef: "", followUp: "", custom: false
    });

    if (!step02.available) {
      add("Historical", "No prior-period evidence was uploaded. Confirm whether this is a new relationship or whether historical records were omitted.");
    }
    if (!step03.ownership.length) {
      add("Company", "Ownership / shareholder structure was not evidenced in the uploaded documents. Request confirmation of the current ownership structure.");
    }
    if (!step03.industry.length) {
      add("Company", "No industry or sector context was found. Request an industry classification and outlook for the borrower's core business.");
    }
    if (step04.auditStatus.value !== "Audited") {
      add("Financial", "Audited financial statements were not confirmed. Request the latest audited financial statements or explain their absence.");
    }
    if (!step04.categories.dscr.length) {
      add("Financial", "Debt Service Coverage Ratio (DSCR) was not found in the evidence. Request DSCR calculation or supporting cash-flow data.");
    }
    if (!step04.supportingProof.length) {
      add("Financial", "No supporting proof (invoices, tax filings, bank statements) was identified. Request documentary support for the reported financial position.");
    }
    if (!step05.anyFlag) {
      add("Risk", "No risk indicators were detected in the submitted documents. Confirm whether this reflects a genuinely low-risk profile or incomplete documentation, since absence of detected language is not evidence of low risk.");
    } else {
      Object.entries(step05.flags).forEach(([key, matches]) => {
        if (matches.length) {
          add("Risk", `Evidence indicates a possible "${key}" condition. Request underwriter clarification on the nature, magnitude, and mitigation of this issue.`);
        }
      });
    }
    if (!step05.structure.collateral.length && !step05.structure.guarantee.length) {
      add("Structure", "Neither collateral nor guarantee support was identified. Confirm the security structure of this facility.");
    }
    if (!step05.structure.covenant.length) {
      add("Structure", "No financial or operating covenants were identified. Confirm whether covenants are contemplated for this facility.");
    }
    return challenges;
  }

  /* ---------------- Step 07: Recommendation Summary ---------------- */
  function buildRecommendation(state) {
    const totalFiles = state.files.length;
    const processedFiles = state.files.filter(f => f.text && f.text.length > 0).length;
    const docCoveragePct = totalFiles ? Math.round((processedFiles / totalFiles) * 100) : 0;

    const financialCatKeys = Object.keys(FINANCIAL_CATEGORIES);
    const financialFound = financialCatKeys.filter(k => state.step04.categories[k].length > 0).length;

    const riskCatKeys = Object.keys(RISK_CATEGORIES);
    const riskFound = riskCatKeys.filter(k => state.step05.flags[k].length > 0).length;

    const requiredAreas = [
      { label: "Operations evidenced", ok: state.step03.operations.length > 0 },
      { label: "Sector / industry effects evidenced", ok: state.step03.industry.length > 0 },
      { label: "Peer / competitive comparison evidenced", ok: state.step03.competitivePosition.length > 0 },
      { label: "Collateral or guarantee evidenced", ok: state.step05.structure.collateral.length > 0 || state.step05.structure.guarantee.length > 0 },
      { label: "Covenants evidenced", ok: state.step05.structure.covenant.length > 0 },
      { label: "Facility / deal structure evidenced", ok: state.step05.structure.facilityStructure.length > 0 || state.step05.structure.tenor.length > 0 }
    ];

    return {
      totalFiles, processedFiles, docCoveragePct,
      financialFound, financialTotal: financialCatKeys.length,
      riskFound, riskTotal: riskCatKeys.length,
      evidenceAnchorCount: state.step01.evidenceAnchorCount,
      requiredAreas
    };
  }

  return {
    buildSentenceIndex,
    runStep01, runStep02, runStep03, runStep04, runStep05,
    generateChallenges, buildRecommendation,
    FINANCIAL_CATEGORIES, RISK_CATEGORIES, COMPANY_CATEGORIES, STRUCTURE_CATEGORIES
  };
})();
