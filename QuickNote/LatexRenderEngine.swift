//
//  LatexRenderEngine.swift
//  QuickNote
//
//  共用 LaTeX / Markdown 渲染引擎（唯一解析來源）：
//  ・由 PDFExporter 已驗證的雙模 JS 編譯器原樣抽取，PDF 匯出與面板預覽共同調用，
//    徹底消除兩套解析邏輯不一致（匯出正常、預覽破碎）的問題。
//  ・compilerJS：decodeUTF8Base64 / escapeHTML / loadScript / loadCSS（CDN 超時可參數化，
//    預設 8000ms）/ MATH_ENVS / readGroup / extractMacros / stripLatexComments /
//    splitTopLevelMathRows / compileFullLatexDocument（含 \today 本地日期、
//    可選 mathFallback 離線回呼）/ renderMarkdownAndLatex（marked 缺席時 plain-note 降級）。
//  ・unicodeFallbackJS：純 JS LaTeX→Unicode 離線降級（僅預覽宿主在全部 CDN 失敗時啟用）。
//  ・宿主差異僅限外殼 CSS 主題與互動橋接：PDF=白色 A4 印刷；預覽=透明毛玻璃深淺自適應。
//

import Foundation

enum LatexRenderEngine {

    /// 共用雙模編譯器（PDF 與預覽唯一解析來源）
    static let compilerJS: String = ##"""
    const TODAY_STR = (() => { const d = new Date(); return `${d.getFullYear()}年${d.getMonth()+1}月${d.getDate()}日`; })();

            function decodeUTF8Base64(b64) {
              const bin = atob(b64);
              const bytes = new Uint8Array(bin.length);
              for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
              return new TextDecoder("utf-8").decode(bytes);
            }


            function loadScript(urls, timeoutMs = 8000) {
              return new Promise((resolve) => {
                const tryNext = (i) => {
                  if (i >= urls.length) { resolve(false); return; }
                  const s = document.createElement("script");
                  s.src = urls[i];
                  let settled = false;
                  const done = (ok) => {
                    if (settled) return;
                    settled = true;
                    if (ok) resolve(true); else tryNext(i + 1);
                  };
                  s.onload = () => done(true);
                  s.onerror = () => done(false);
                  document.head.appendChild(s);
                  setTimeout(() => done(false), timeoutMs);
                };
                tryNext(0);
              });
            }

            function loadCSS(urls, timeoutMs = 8000) {
              return new Promise((resolve) => {
                const tryNext = (i) => {
                  if (i >= urls.length) { resolve(false); return; }
                  const l = document.createElement("link");
                  l.rel = "stylesheet";
                  l.href = urls[i];
                  let settled = false;
                  const done = (ok) => {
                    if (settled) return;
                    settled = true;
                    if (ok) resolve(true); else tryNext(i + 1);
                  };
                  l.onload = () => done(true);
                  l.onerror = () => done(false);
                  document.head.appendChild(l);
                  setTimeout(() => done(false), timeoutMs);
                };
                tryNext(0);
              });
            }

            function escapeHTML(s) {
              return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
            }


            const MATH_ENVS = new Set([
              "equation", "equation*", "align", "align*", "aligned",
              "gather", "gather*", "gathered", "multline", "multline*",
              "split", "cases", "rcases", "dcases",
              "matrix", "pmatrix", "bmatrix", "Bmatrix", "vmatrix", "Vmatrix",
              "smallmatrix", "array", "CD", "eqnarray", "eqnarray*"
            ]);

            function hasQuotePrefix(str, idx) {
              const lineStart = idx === 0 ? 0 : str.lastIndexOf("\n", idx - 1) + 1;
              return /^\s*>/.test(str.slice(lineStart, idx));
            }

            // ==================== 核心：花括號平衡讀取器與雙模編譯器 ====================
            // 讀取從 pos 開始的 {...} 或 [...] 參數，返回 { content, end }（end 為閉合括號後一位）
            function readGroup(str, pos, openCh = "{", closeCh = "}") {
              while (pos < str.length && (str[pos] === " " || str[pos] === "\t")) pos++;
              if (str[pos] !== openCh) return null;
              let depth = 1, i = pos + 1;
              while (i < str.length && depth > 0) {
                if (str[i] === "\\") { i += 2; continue; }
                if (str[i] === openCh) depth++;
                else if (str[i] === closeCh) depth--;
                i++;
              }
              return depth === 0 ? { content: str.slice(pos + 1, i - 1), end: i } : null;
            }

            // 提取導言區與全文中的 \newcommand / \renewcommand / \providecommand / \DeclareMathOperator
            function extractMacros(src) {
              const macros = {
                "\\bm": "\\boldsymbol{#1}", // 兼容 bm 宏包
                "\\TeX": "\\textrm{T\\kern-.1667em\\lower.5ex\\hbox{E}\\kern-.125emX}",
                "\\LaTeX": "\\textrm{L\\kern-.325em\\raise.21ex\\hbox{\\scriptstyle{A}}\\kern-.17em\\TeX}"
              };
              let out = "", i = 0;
              while (i < src.length) {
                // \newcommand{\name}[n]{body} 或 \newcommand\name[n]{body}
                const mCmd = src.slice(i).match(/^\\(?:new|renew|provide)command\*?/);
                if (mCmd) {
                  let p = i + mCmd[0].length;
                  while (p < src.length && (src[p] === " " || src[p] === "\t")) p++;
                  let macroName = null;
                  const nameGrp = readGroup(src, p, "{", "}");
                  if (nameGrp) {
                    macroName = nameGrp.content.trim();
                    p = nameGrp.end;
                  } else {
                    const bare = src.slice(p).match(/^\\[a-zA-Z]+/);
                    if (bare) {
                      macroName = bare[0];
                      p += bare[0].length;
                    }
                  }
                  if (macroName) {
                    const optArgs = readGroup(src, p, "[", "]");
                    if (optArgs) p = optArgs.end;
                    const optDefault = readGroup(src, p, "[", "]");
                    if (optDefault) p = optDefault.end;
                    const bodyGrp = readGroup(src, p, "{", "}");
                    if (bodyGrp) {
                      macros[macroName] = bodyGrp.content;
                      i = bodyGrp.end;
                      continue;
                    }
                  }
                }
                // \DeclareMathOperator*{\argmin}{arg\,min}
                const mOp = src.slice(i).match(/^\\DeclareMathOperator(\*?)/);
                if (mOp) {
                  const star = mOp[1] === "*" ? "*" : "";
                  let p = i + mOp[0].length;
                  while (p < src.length && (src[p] === " " || src[p] === "\t")) p++;
                  let opName = null;
                  const nameGrp = readGroup(src, p, "{", "}");
                  if (nameGrp) {
                    opName = nameGrp.content.trim();
                    p = nameGrp.end;
                  } else {
                    const bare = src.slice(p).match(/^\\[a-zA-Z]+/);
                    if (bare) {
                      opName = bare[0];
                      p += bare[0].length;
                    }
                  }
                  if (opName) {
                    const bodyGrp = readGroup(src, p, "{", "}");
                    if (bodyGrp) {
                      macros[opName] = `\\operatorname${star}{${bodyGrp.content}}`;
                      i = bodyGrp.end;
                      continue;
                    }
                  }
                }
                out += src[i++];
              }
              return { cleaned: out, macros };
            }

            // 剝離未轉義的 % 行尾註釋（保留 \%）
            function stripLatexComments(src) {
              return src.split("\n").map(line => {
                for (let i = 0; i < line.length; i++) {
                  if (line[i] === "\\") { i++; continue; }
                  if (line[i] === "%") return line.slice(0, i);
                }
                return line;
              }).join("\n");
            }

            // 在多行數學環境中僅按頂層 \\ 切分（保護內層 cases / matrix 等環境的 \\）
            function splitTopLevelMathRows(inner) {
              const rows = [];
              let start = 0;
              let braceDepth = 0;
              let envDepth = 0;
              for (let idx = 0; idx < inner.length; idx++) {
                if (inner[idx] === "\\") {
                  if (inner.startsWith("\\begin{", idx)) {
                    envDepth++;
                  } else if (inner.startsWith("\\end{", idx)) {
                    if (envDepth > 0) envDepth--;
                  } else if (inner[idx + 1] === "\\" && braceDepth === 0 && envDepth === 0) {
                    rows.push(inner.slice(start, idx));
                    idx++;
                    start = idx + 1;
                    continue;
                  }
                  idx++;
                  continue;
                }
                if (inner[idx] === "{") braceDepth++;
                else if (inner[idx] === "}" && braceDepth > 0) braceDepth--;
              }
              rows.push(inner.slice(start));
              return rows;
            }

            // 完整 LaTeX 文檔編譯器（當檢測到 \documentclass 或 \begin{document} 時調用）
            function compileFullLatexDocument(rawTex, hasKatex, mathFallback = null) {
              const verbatimStore = [];
              const mathStore = [];
              const footnotes = [];
              const refMap = {}; // label -> { num, id }

              // 1. 最先保護 \begin{verbatim} / \begin{lstlisting} / \verb
              let s = rawTex.replace(/\\begin\{(verbatim|lstlisting)\}([\s\S]*?)\\end\{\1\}/g, (_, _env, code) => {
                const id = `ZXQVERB${verbatimStore.length}ZXQ`;
                verbatimStore.push(`<pre><code>${escapeHTML(code.replace(/^\n+|\n+$/g, ""))}</code></pre>`);
                return id;
              });
              s = s.replace(/\\verb([^a-zA-Z0-9\s])([\s\S]*?)\1/g, (_, _delim, code) => {
                const id = `ZXQVERB${verbatimStore.length}ZXQ`;
                verbatimStore.push(`<code>${escapeHTML(code)}</code>`);
                return id;
              });

              // 2. 去註釋 & 切分導言區與正文
              s = stripLatexComments(s);
              const { cleaned, macros } = extractMacros(s);
              s = cleaned;

              let preamble = "", body = s;
              const docBegin = s.indexOf("\\begin{document}");
              const docEnd = s.lastIndexOf("\\end{document}");
              if (docBegin !== -1) {
                preamble = s.slice(0, docBegin);
                body = s.slice(docBegin + 16, docEnd !== -1 ? docEnd : s.length);
              }

              // 解析導言區元數據 (\title, \author, \date, \newtheorem)
              const meta = { title: "", author: "", date: "", theorems: {} };
              for (const key of ["title", "author", "date"]) {
                const mKey = preamble.match(new RegExp("\\\\" + key + "(?![a-zA-Z])"));
                if (mKey) {
                  const g = readGroup(preamble, mKey.index + key.length + 1);
                  if (g) meta[key] = g.content;
                }
              }
              const thmRe = /\\newtheorem\{(\w+)\}(?:\[(\w+)\])?\{([^}]+)\}(?:\[(\w+)\])?/g;
              let tm;
              while ((tm = thmRe.exec(preamble)) !== null) {
                meta.theorems[tm[1]] = { title: tm[3], sharedCounter: tm[2] || null, within: tm[4] || null };
              }

              // 3. 提取全部數學環境，處理自動編號 (\tag) 與 \label 綁定
              let eqCounter = 0;
              const NUMBERED_ENVS = new Set(["equation", "align", "gather", "multline", "eqnarray"]);

              function renderMathToken(tex, displayMode, envName = null) {
                let anchorId = "";
                let processed = tex;

                if (displayMode && envName && NUMBERED_ENVS.has(envName)) {
                  if (envName === "align" || envName === "gather" || envName === "eqnarray") {
                    const openPrefix = `\\begin{${envName}}`;
                    const closeSuffix = `\\end{${envName}}`;
                    let inner = processed.trim();
                    if (inner.startsWith(openPrefix) && inner.endsWith(closeSuffix)) {
                      inner = inner.slice(openPrefix.length, inner.length - closeSuffix.length);
                    }
                    const rows = splitTopLevelMathRows(inner);
                    const mappedInner = rows.map(row => {
                      if (!row.trim()) return row;
                      const hasNoNum = /\\(?:nonumber|notag)\b/.test(row);
                      row = row.replace(/\\(?:nonumber|notag)\b/g, "");
                      let rowLabel = null;
                      row = row.replace(/\\label\{([^}]+)\}/g, (_, lb) => { rowLabel = lb.trim(); return ""; });
                      if (!hasNoNum) {
                        eqCounter++;
                        if (rowLabel) {
                          anchorId = anchorId || `eq-${eqCounter}`;
                          refMap[rowLabel] = { num: String(eqCounter), id: `eq-${eqCounter}` };
                        }
                        return `${row} \\tag{${eqCounter}}`;
                      }
                      return row;
                    }).join("\\\\");
                    // KaTeX 渲染帶 \tag 的多行環境需使用星號環境 (eqnarray* 映至 align*)
                    const katexEnv = envName === "eqnarray" ? "align*" : `${envName}*`;
                    processed = `\\begin{${katexEnv}}${mappedInner}\\end{${katexEnv}}`;
                  } else {
                    // 單編號環境 (equation / multline)
                    const hasNoNum = /\\(?:nonumber|notag)\b/.test(processed);
                    processed = processed.replace(/\\(?:nonumber|notag)\b/g, "");
                    let eqLabel = null;
                    processed = processed.replace(/\\label\{([^}]+)\}/g, (_, lb) => { eqLabel = lb.trim(); return ""; });
                    if (!hasNoNum) {
                      eqCounter++;
                      anchorId = `eq-${eqCounter}`;
                      if (eqLabel) refMap[eqLabel] = { num: String(eqCounter), id: anchorId };
                      processed = processed.replace(/\\end\{[^}]+\}$/, m => `\\tag{${eqCounter}}\n${m}`);
                    }
                  }
                } else {
                  processed = processed.replace(/\\label\{([^}]+)\}/g, "");
                }

                const html = hasKatex
                  ? katex.renderToString(processed.trim(), {
                      displayMode,
                      macros,
                      throwOnError: false,
                      strict: false,
                      trust: true
                    })
                  : (mathFallback ? mathFallback(processed, displayMode) : `<code>${escapeHTML(processed)}</code>`);

                const wrapped = anchorId ? `<span id="${anchorId}">${html}</span>` : html;
                const token = `ZXQMATH${mathStore.length}ZXQ`;
                mathStore.push(wrapped);
                return token;
              }

              // 掃描 body 提取數學環境：\begin{math_env}、\[...\]、\(...\)、$$...$$、$...$
              let bOut = "", p = 0;
              while (p < body.length) {
                if (body.startsWith("\\begin{", p)) {
                  const g = readGroup(body, p + 6);
                  if (g && MATH_ENVS.has(g.content)) {
                    const env = g.content;
                    const openTag = `\\begin{${env}}`;
                    const closeTag = `\\end{${env}}`;
                    let depth = 1;
                    let scanPos = g.end;
                    let envEnd = -1;
                    while (scanPos < body.length && depth > 0) {
                      const nextOpen = body.indexOf(openTag, scanPos);
                      const nextClose = body.indexOf(closeTag, scanPos);
                      if (nextClose === -1) break;
                      if (nextOpen !== -1 && nextOpen < nextClose) {
                        depth++;
                        scanPos = nextOpen + openTag.length;
                      } else {
                        depth--;
                        if (depth === 0) {
                          envEnd = nextClose + closeTag.length;
                          break;
                        }
                        scanPos = nextClose + closeTag.length;
                      }
                    }
                    if (envEnd !== -1) {
                      const fullEnv = body.slice(p, envEnd);
                      bOut += renderMathToken(fullEnv, true, env);
                      p = envEnd;
                      continue;
                    }
                  }
                }
                if (body[p] === "\\" && body[p + 1] === "[") {
                  const endPos = body.indexOf("\\]", p + 2);
                  if (endPos !== -1) {
                    bOut += renderMathToken(body.slice(p + 2, endPos), true);
                    p = endPos + 2; continue;
                  }
                }
                if (body[p] === "\\" && body[p + 1] === "(") {
                  const endPos = body.indexOf("\\)", p + 2);
                  if (endPos !== -1) {
                    bOut += renderMathToken(body.slice(p + 2, endPos), false);
                    p = endPos + 2; continue;
                  }
                }
                if (body[p] === "$" && body[p + 1] === "$") {
                  const endPos = body.indexOf("$$", p + 2);
                  if (endPos !== -1) {
                    bOut += renderMathToken(body.slice(p + 2, endPos), true);
                    p = endPos + 2; continue;
                  }
                }
                if (body[p] === "\\" && (body[p + 1] === "$" || body[p + 1] === "\\" || body[p + 1] === "%" || body[p + 1] === "#")) {
                  bOut += body.slice(p, p + 2); p += 2; continue;
                }
                if (body[p] === "$") {
                  let q = p + 1;
                  while (q < body.length && body[q] !== "\n") {
                    if (body[q] === "\\") { q += 2; continue; }
                    if (body[q] === "$") break;
                    q++;
                  }
                  if (q < body.length && body[q] === "$") {
                    bOut += renderMathToken(body.slice(p + 1, q), false);
                    p = q + 1; continue;
                  }
                }
                bOut += body[p++];
              }
              body = bOut;

              // 4. 行內富文本與特殊轉義遞歸渲染器
              function formatInline(txt) {
                let res = escapeHTML(txt);
                res = res.replace(/\\today\b/g, TODAY_STR);
                // 遞歸處理嵌套命令：\textbf, \textit, \underline, \texttt, \emph, \large, \footnote
                const inlineCmds = {
                  textbf: c => `<strong>${c}</strong>`,
                  textit: c => `<em>${c}</em>`,
                  emph: c => `<em>${c}</em>`,
                  underline: c => `<u>${c}</u>`,
                  texttt: c => `<code>${c}</code>`,
                  large: c => `<span style="font-size:1.15em">${c}</span>`,
                  url: c => `<a class="ltx-ref" href="${c}">${c}</a>`,
                  footnote: c => {
                    const n = footnotes.length + 1;
                    footnotes.push(c);
                    return `<sup id="fnref-${n}"><a class="ltx-ref" href="#fn-${n}">[${n}]</a></sup>`;
                  }
                };
                let changed = true;
                while (changed) {
                  changed = false;
                  for (const [cmd, fn] of Object.entries(inlineCmds)) {
                    const needle = "\\" + cmd + "{";
                    let searchFrom = 0;
                    while (true) {
                      const idx = res.indexOf(needle, searchFrom);
                      if (idx === -1) break;
                      if (idx > 0 && res[idx - 1] === "\\") {
                        searchFrom = idx + needle.length;
                        continue;
                      }
                      const g = readGroup(res, idx + cmd.length + 1);
                      if (g) {
                        res = res.slice(0, idx) + fn(formatInline(g.content)) + res.slice(g.end);
                        changed = true;
                      }
                      break;
                    }
                  }
                  // \href{url}{text}
                  let hrefFrom = 0;
                  while (true) {
                    const hIdx = res.indexOf("\\href{", hrefFrom);
                    if (hIdx === -1) break;
                    if (hIdx > 0 && res[hIdx - 1] === "\\") {
                      hrefFrom = hIdx + 6;
                      continue;
                    }
                    const gUrl = readGroup(res, hIdx + 5);
                    if (gUrl) {
                      const gText = readGroup(res, gUrl.end);
                      if (gText) {
                        res = res.slice(0, hIdx) + `<a class="ltx-ref" href="${gUrl.content}">${formatInline(gText.content)}</a>` + res.slice(gText.end);
                        changed = true;
                      }
                    }
                    break;
                  }
                }

                // 處理特殊轉義字元與間距命令（交叉引用留待所有章節/表格掃描完後統一替換）
                res = res
                  .replace(/\\\\/g, "<br>")
                  .replace(/\\textbackslash(?:\{\})?/g, "&#92;")
                  .replace(/\\~(?:\{\})?/g, "~")
                  .replace(/\\\^(?:\{\})?/g, "^")
                  .replace(/\\#/g, "#")
                  .replace(/\\\$/g, "$")
                  .replace(/\\%/g, "%")
                  .replace(/\\&amp;/g, "&amp;")
                  .replace(/\\_/g, "_")
                  .replace(/\\\{/g, "{")
                  .replace(/\\\}/g, "}")
                  .replace(/\\qquad\b/g, "&emsp;&emsp;")
                  .replace(/\\quad\b/g, "&emsp;")
                  .replace(/\\,/g, "&thinsp;")
                  .replace(/\\TeX\s*book/g, "TeXbook")
                  .replace(/\\TeX\b/g, "TeX")
                  .replace(/\\LaTeX\b/g, "LaTeX")
                  .replace(/`([^`\n]+)`/g, "<code>$1</code>"); // 兼容測試文檔正文中的反引號
                return res;
              }

              // 5. 掃描章節、定理、表格、列表、摘要、文獻並維護計數器
              let secCount = 0, subsecCount = 0, tabCount = 0, thmCount = 0, bibCount = 0;
              const blockStore = [];
              function pushBlock(html) {
                const id = `ZXQBLK${blockStore.length}ZXQ`;
                blockStore.push(html);
                return `\n\n${id}\n\n`;
              }

              // \maketitle
              body = body.replace(/\\maketitle\b/g, () => {
                if (!meta.title) return "";
                const cleanTitle = meta.title.replace(/\\large\b/g, "");
                return pushBlock(
                  `<div class="doc-title-block">` +
                  `<div class="doc-title">${formatInline(cleanTitle)}</div>` +
                  (meta.author ? `<div class="doc-author">${formatInline(meta.author)}</div>` : "") +
                  (meta.date ? `<div class="doc-date">${formatInline(meta.date)}</div>` : "") +
                  `</div>`
                );
              });

              // abstract 環境
              body = body.replace(/\\begin\{abstract\}([\s\S]*?)\\end\{abstract\}/g, (_, content) => {
                return pushBlock(
                  `<div class="doc-abstract"><div class="doc-abstract-title">摘要 / Abstract</div>` +
                  `<p>${formatInline(content.trim())}</p></div>`
                );
              });

              // 表格環境 table + tabular
              body = body.replace(/\\begin\{table\}(?:\[[^\]]*\])?([\s\S]*?)\\end\{table\}/g, (_, inner) => {
                tabCount++;
                let capText = "";
                const capIdx = inner.indexOf("\\caption");
                if (capIdx !== -1) {
                  const g = readGroup(inner, capIdx + 8);
                  if (g) capText = g.content.replace(/\\label\{[^}]+\}/g, "").trim();
                }
                const lbMatch = inner.match(/\\label\{([^}]+)\}/);
                if (lbMatch) {
                  refMap[lbMatch[1].trim()] = { num: String(tabCount), id: `tab-${tabCount}` };
                }
                const tabMatch = inner.match(/\\begin\{tabular\}\{([^}]*)\}([\s\S]*?)\\end\{tabular\}/);
                let tableHTML = "";
                if (tabMatch) {
                  const aligns = [...tabMatch[1].replace(/[^lcr]/g, "")].map(c =>
                    c === "c" ? "center" : c === "r" ? "right" : "left"
                  );
                  const rawRows = tabMatch[2]
                    .replace(/\\toprule|\\bottomrule/g, "")
                    .trim()
                    .split(/\\\\/);
                  const parsedRows = [];
                  for (let r of rawRows) {
                    r = r.trim();
                    if (!r) continue;
                    const startsWithMid = /^\\midrule\b/.test(r);
                    const endsWithMid = /\\midrule\s*$/.test(r);
                    if (startsWithMid && parsedRows.length > 0) {
                      parsedRows[parsedRows.length - 1].hasMid = true;
                    }
                    r = r.replace(/\\midrule/g, "").trim();
                    if (!r) continue;
                    // 按未轉義 & 分列
                    const cols = r.split(/(?<!\\)&/);
                    const tds = cols.map((col, idx) => {
                      const al = aligns[idx] || "left";
                      return `<td style="text-align:${al}">${formatInline(col.trim())}</td>`;
                    }).join("");
                    parsedRows.push({ tds, hasMid: endsWithMid && !startsWithMid });
                  }
                  const trHTML = parsedRows
                    .map(row => `<tr${row.hasMid ? ' class="midrule"' : ""}>${row.tds}</tr>`)
                    .join("");
                  tableHTML = `<table class="booktabs">${trHTML}</table>`;
                }
                return pushBlock(
                  `<figure class="ltx-table" id="tab-${tabCount}">` +
                  (capText ? `<div class="ltx-caption">表 ${tabCount}：${formatInline(capText)}</div>` : "") +
                  tableHTML + `</figure>`
                );
              });

              // 章節與定理按文檔出現順序掃描（保證 1.1 等父子計數器精確）
              const thmEnvNames = Array.from(new Set([
                "theorem", "lemma", "proof",
                ...Object.keys(meta.theorems)
              ])).join("|");
              const secOrThmRe = new RegExp(
                `\\\\(section|subsection)(\\*?)\\{((?:[^{}]|\\{[^{}]*\\})*)\\}(?:\\s*\\\\label\\{([^}]+)\\})?` +
                `|\\\\begin\\{(${thmEnvNames})\\}(?:\\[([^\\]]*)\\])?([\\s\\S]*?)\\\\end\\{\\5\\}`,
                "g"
              );
              body = body.replace(secOrThmRe, (match, secType, secStar, secTitle, secLabel, envName, optTitle, envBody) => {
                if (secType === "section") {
                  if (secStar === "*") {
                    return pushBlock(`<h2 class="ltx-sec">${formatInline(secTitle)}</h2>`);
                  }
                  secCount++; subsecCount = 0; thmCount = 0;
                  const secId = `sec-${secCount}`;
                  if (secLabel) refMap[secLabel.trim()] = { num: String(secCount), id: secId };
                  return pushBlock(`<h2 class="ltx-sec" id="${secId}">${secCount}&emsp;${formatInline(secTitle)}</h2>`);
                }
                if (secType === "subsection") {
                  if (secStar === "*") {
                    return pushBlock(`<h3 class="ltx-subsec">${formatInline(secTitle)}</h3>`);
                  }
                  subsecCount++;
                  const subNum = `${secCount}.${subsecCount}`;
                  const subId = `sec-${secCount}-${subsecCount}`;
                  if (secLabel) refMap[secLabel.trim()] = { num: subNum, id: subId };
                  return pushBlock(`<h3 class="ltx-subsec" id="${subId}">${subNum}&emsp;${formatInline(secTitle)}</h3>`);
                }
                if (envName === "proof") {
                  return pushBlock(
                    `<div class="ltx-proof"><span class="ltx-proof-head">Proof.</span>` +
                    `${formatInline(envBody.trim())}<span class="ltx-qed">&#9633;</span></div>`
                  );
                }
                // theorem / lemma / 自定義定理環境
                thmCount++;
                const numStr = secCount > 0 ? `${secCount}.${thmCount}` : `${thmCount}`;
                const defTitle = (meta.theorems[envName] && meta.theorems[envName].title) || envName;
                let cleanBody = envBody;
                const lbMatch = cleanBody.match(/\\label\{([^}]+)\}/);
                if (lbMatch) {
                  refMap[lbMatch[1].trim()] = { num: numStr, id: `thm-${numStr}` };
                  cleanBody = cleanBody.replace(/\\label\{[^}]+\}/g, "");
                }
                const head = `${defTitle} ${numStr}` + (optTitle ? ` (${formatInline(optTitle)})` : "");
                return pushBlock(
                  `<div class="ltx-theorem" id="thm-${numStr}">` +
                  `<span class="ltx-thm-head">${head}.</span>${formatInline(cleanBody.trim())}</div>`
                );
              });

              // 多級嵌套列表 (enumerate / itemize)：自內向外迭代替換
              const listRe = /\\begin\{(enumerate|itemize)\}(?:\[[^\]]*\])?((?:(?!\\begin\{(?:enumerate|itemize)\})[\s\S])*?)\\end\{\1\}/;
              while (listRe.test(body)) {
                body = body.replace(listRe, (_, tag, inner) => {
                  const htmlTag = tag === "enumerate" ? "ol" : "ul";
                  const parts = inner.split(/\\item\b/).slice(1);
                  const lis = parts.map(it => `<li>${formatInline(it.trim())}</li>`).join("");
                  return pushBlock(`<${htmlTag}>${lis}</${htmlTag}>`);
                });
              }

              // 參考文獻 (thebibliography)
              body = body.replace(/\\begin\{thebibliography\}\{[^}]*\}([\s\S]*?)\\end\{thebibliography\}/g, (_, inner) => {
                const items = inner.split(/\\bibitem\{([^}]+)\}/).slice(1);
                let bibHTML = `<div class="ltx-bib"><h2 class="ltx-sec">參考文獻 / References</h2>`;
                for (let k = 0; k < items.length; k += 2) {
                  bibCount++;
                  const key = items[k].trim();
                  const content = items[k + 1] || "";
                  refMap[key] = { num: String(bibCount), id: `bib-${bibCount}` };
                  bibHTML += `<div class="ltx-bibitem" id="bib-${bibCount}">[${bibCount}] ${formatInline(content.trim())}</div>`;
                }
                bibHTML += `</div>`;
                return pushBlock(bibHTML);
              });

              // 6. 普通段落組裝
              let finalHTML = body.split(/\n\s*\n/).map(para => {
                const t = para.trim();
                if (!t) return "";
                if (/^ZXQ(?:BLK|VERB)\d+ZXQ$/.test(t)) return t;
                return `<p>${formatInline(t)}</p>`;
              }).join("\n");

              // 還原塊級組件
              let guard = 0;
              while (finalHTML.includes("ZXQBLK") && guard++ < 10) {
                finalHTML = finalHTML.replace(/ZXQBLK(\d+)ZXQ/g, (_, idx) => blockStore[Number(idx)]);
              }

              // 解析所有交叉引用 \eqref, \ref, \cite
              finalHTML = finalHTML
                .replace(/\\eqref\{([^}]+)\}/g, (_, k) => {
                  const r = refMap[k.trim()];
                  return r ? `<a class="ltx-ref" href="#${r.id}">(${r.num})</a>` : `<strong>(??)</strong>`;
                })
                .replace(/\\ref\{([^}]+)\}/g, (_, k) => {
                  const r = refMap[k.trim()];
                  return r ? `<a class="ltx-ref" href="#${r.id}">${r.num}</a>` : `<strong>??</strong>`;
                })
                .replace(/\\cite\{([^}]+)\}/g, (_, keys) => {
                  const links = keys.split(",").map(k => {
                    const r = refMap[k.trim()];
                    return r ? `<a class="ltx-ref" href="#${r.id}">${r.num}</a>` : "??";
                  }).join(", ");
                  return `[${links}]`;
                });

              // 追加底部腳註區
              if (footnotes.length > 0) {
                const fnItems = footnotes.map((fn, idx) =>
                  `<div id="fn-${idx + 1}"><sup>${idx + 1}</sup> ${fn} <a class="ltx-ref" href="#fnref-${idx + 1}">&#8617;</a></div>`
                ).join("");
                finalHTML += `<div class="ltx-footnotes">${fnItems}</div>`;
              }

              // 最後一步：還原 KaTeX 數學公式與 Verbatim 程式碼塊（絕對不受任何轉義污染）
              finalHTML = finalHTML.replace(/ZXQMATH(\d+)ZXQ/g, (_, idx) => mathStore[Number(idx)]);
              finalHTML = finalHTML.replace(/ZXQVERB(\d+)ZXQ/g, (_, idx) => verbatimStore[Number(idx)]);
              return finalHTML;
            }

            function renderMarkdownAndLatex(raw, hasKatex, mathFallback = null) {
              // 1. 檢測到完整 LaTeX 文檔標記 -> 直接走完整 LaTeX 編譯器（繞開 marked 破壞）
              if (/\\documentclass\b|\\begin\{document\}/.test(raw)) {
                return compileFullLatexDocument(raw, hasKatex, mathFallback);
              }

              // 2. 日常 Markdown + LaTeX 混合模式：先保護 verbatim，再提取 \newcommand 宏並在 pushMath 中傳入 macros
              const codeStore = [];
              const mathStore = [];
              function pushCode(segment) {
                const id = "ZXQCODE" + codeStore.length + "ZXQ";
                codeStore.push(segment);
                return id;
              }
              let protectedRaw = raw.replace(/\\begin\{(verbatim|lstlisting)\}([\s\S]*?)\\end\{\1\}/g, (_, _env, code) => {
                return "\n\n" + pushCode(`<pre><code>${escapeHTML(code.replace(/^\n+|\n+$/g, ""))}</code></pre>`) + "\n\n";
              });
              protectedRaw = protectedRaw.replace(/\\verb([^a-zA-Z0-9\s])([\s\S]*?)\1/g, (_, _delim, code) => {
                return pushCode(`<code>${escapeHTML(code)}</code>`);
              });

              const { cleaned: mdSource, macros } = extractMacros(protectedRaw);
              raw = mdSource;
              const n = raw.length;
              let out = "";
              let i = 0;

              function pushMath(tex, displayMode, stripQuote) {
                if (!hasKatex) return mathFallback ? mathFallback(tex, displayMode) : tex;
                let clean = tex;
                if (stripQuote) {
                  clean = clean.split("\n").map((ln, idx) => {
                    return idx === 0 ? ln : ln.replace(/^\s*(?:>\s?)+/, "");
                  }).join("\n");
                }
                clean = clean.trim();
                if (!clean) return "";
                const html = katex.renderToString(clean, {
                  displayMode: displayMode,
                  macros: macros,
                  throwOnError: false,
                  strict: false,
                  trust: true
                });
                const id = "ZXQMATH" + mathStore.length + "ZXQ";
                mathStore.push(html);
                return id;
              }

              while (i < n) {
                // 1. 波浪號程式碼區塊 ~~~ ... ~~~
                if ((i === 0 || raw[i - 1] === "\n") && /^\s{0,3}~~~/.test(raw.slice(i, i + 10))) {
                  const fenceMatch = raw.slice(i).match(/^(\s{0,3})(~{3,})/);
                  if (fenceMatch) {
                    const fence = fenceMatch[2];
                    const searchStart = raw.indexOf("\n", i);
                    let endIdx = -1;
                    if (searchStart !== -1) {
                      const closeRe = new RegExp("\\n\\s{0,3}" + fence + "+\\s*(?=\\n|$)");
                      const m = closeRe.exec(raw.slice(searchStart));
                      if (m) endIdx = searchStart + m.index + m[0].length;
                    }
                    const sliceEnd = endIdx === -1 ? n : endIdx;
                    out += pushCode(raw.slice(i, sliceEnd));
                    i = sliceEnd;
                    continue;
                  }
                }

                // 2. 反引號程式碼區塊 ```...``` 與行內程式碼 `...`
                if (raw[i] === "`") {
                  let ticks = 0;
                  while (i + ticks < n && raw[i + ticks] === "`") ticks++;
                  if (ticks >= 3) {
                    const fence = "`".repeat(ticks);
                    const closeIdx = raw.indexOf(fence, i + ticks);
                    const sliceEnd = closeIdx === -1 ? n : closeIdx + ticks;
                    out += pushCode(raw.slice(i, sliceEnd));
                    i = sliceEnd;
                    continue;
                  } else {
                    const target = "`".repeat(ticks);
                    let j = i + ticks;
                    let found = -1;
                    while (j < n) {
                      if (raw[j] === "\n" && raw[j + 1] === "\n") break;
                      if (raw.startsWith(target, j) && raw[j + ticks] !== "`") {
                        found = j;
                        break;
                      }
                      j++;
                    }
                    if (found !== -1) {
                      out += pushCode(raw.slice(i, found + ticks));
                      i = found + ticks;
                      continue;
                    } else {
                      out += target;
                      i += ticks;
                      continue;
                    }
                  }
                }

                // 3. 反斜線開頭：檢查 \[...\], \(...\), \begin{...}, 或轉義字元 \\ / \$ / \`
                if (raw[i] === "\\" && i + 1 < n) {
                  const nextChar = raw[i + 1];

                  if (nextChar === "\\" || nextChar === "$" || nextChar === "`") {
                    out += raw.slice(i, i + 2);
                    i += 2;
                    continue;
                  }

                  // \[ ... \] 區塊公式
                  if (hasKatex && nextChar === "[") {
                    const closeIdx = raw.indexOf("\\]", i + 2);
                    if (closeIdx !== -1) {
                      out += pushMath(raw.slice(i + 2, closeIdx), true, hasQuotePrefix(raw, i));
                      i = closeIdx + 2;
                      continue;
                    }
                  }

                  // \( ... \) 行內公式
                  if (hasKatex && nextChar === "(") {
                    const closeIdx = raw.indexOf("\\)", i + 2);
                    if (closeIdx !== -1) {
                      out += pushMath(raw.slice(i + 2, closeIdx), false, hasQuotePrefix(raw, i));
                      i = closeIdx + 2;
                      continue;
                    }
                  }

                  // \begin{env} ... \end{env} 獨立數學環境
                  if (hasKatex && raw.startsWith("\\begin{", i)) {
                    const braceEnd = raw.indexOf("}", i + 7);
                    if (braceEnd !== -1 && braceEnd - (i + 7) <= 24) {
                      const envName = raw.slice(i + 7, braceEnd);
                      if (MATH_ENVS.has(envName)) {
                        const openTag = "\\begin{" + envName + "}";
                        const closeTag = "\\end{" + envName + "}";
                        let depth = 1;
                        let pos = braceEnd + 1;
                        let envEnd = -1;
                        while (pos < n && depth > 0) {
                          const nextOpen = raw.indexOf(openTag, pos);
                          const nextClose = raw.indexOf(closeTag, pos);
                          if (nextClose === -1) break;
                          if (nextOpen !== -1 && nextOpen < nextClose) {
                            depth++;
                            pos = nextOpen + openTag.length;
                          } else {
                            depth--;
                            if (depth === 0) {
                              envEnd = nextClose + closeTag.length;
                              break;
                            }
                            pos = nextClose + closeTag.length;
                          }
                        }
                        if (envEnd !== -1) {
                          out += pushMath(raw.slice(i, envEnd), true, hasQuotePrefix(raw, i));
                          i = envEnd;
                          continue;
                        }
                      }
                    }
                  }
                }

                // 4. $$ ... $$ 區塊公式（支援單行與跨行）
                if (hasKatex && raw[i] === "$" && raw[i + 1] === "$") {
                  let j = i + 2;
                  let closeIdx = -1;
                  while (j < n - 1) {
                    if (raw[j] === "\\") { j += 2; continue; }
                    if (raw[j] === "$" && raw[j + 1] === "$") { closeIdx = j; break; }
                    j++;
                  }
                  if (closeIdx !== -1) {
                    out += pushMath(raw.slice(i + 2, closeIdx), true, hasQuotePrefix(raw, i));
                    i = closeIdx + 2;
                    continue;
                  }
                }

                // 5. $ ... $ 行內公式（同段單行、支援內部空白與花括號、排除貨幣誤判）
                if (hasKatex && raw[i] === "$" && raw[i + 1] !== "$") {
                  let j = i + 1;
                  let braceDepth = 0;
                  let closeIdx = -1;
                  while (j < n) {
                    if (raw[j] === "\n") break;
                    if (raw[j] === "\\") { j += 2; continue; }
                    if (raw[j] === "{") { braceDepth++; j++; continue; }
                    if (raw[j] === "}") { if (braceDepth > 0) braceDepth--; j++; continue; }
                    if (raw[j] === "$" && braceDepth === 0) {
                      if (raw[j + 1] === "$") break;
                      closeIdx = j;
                      break;
                    }
                    j++;
                  }
                  if (closeIdx !== -1) {
                    const inner = raw.slice(i + 1, closeIdx);
                    const afterClose = raw.slice(closeIdx + 1);
                    const isCurrencyPair = /^\d[\d,.]*\s/.test(inner) && /^\d/.test(afterClose);
                    if (isCurrencyPair) {
                      const trailDigits = afterClose.match(/^\d[\d,.]*/)[0];
                      out += raw.slice(i, closeIdx + 1 + trailDigits.length);
                      i = closeIdx + 1 + trailDigits.length;
                      continue;
                    }
                    if (inner.trim().length > 0) {
                      out += pushMath(inner, false, false);
                      i = closeIdx + 1;
                      continue;
                    }
                  }
                }

                out += raw[i];
                i++;
              }

              // 還原程式碼區塊 -> 執行 Markdown 解析 -> 嵌入渲染好的 KaTeX HTML
              let html;
              if (typeof marked !== "undefined") {
                out = out.replace(/ZXQCODE(\d+)ZXQ/g, (_, idx) => codeStore[Number(idx)]);
                html = marked.parse(out, { gfm: true, breaks: true });
              } else {
                html = '<div class="plain-note">' + escapeHTML(out) + '</div>';
                html = html.replace(/ZXQCODE(\d+)ZXQ/g, (_, idx) => codeStore[Number(idx)]);
              }
              html = html.replace(/ZXQMATH(\d+)ZXQ/g, (_, idx) => mathStore[Number(idx)]);
              return html;
            }
    """##

    /// 離線 Unicode 數學降級（預覽宿主專用；PDF 宿主維持原純文字降級）
    static let unicodeFallbackJS: String = ##"""
    const UNI_MAP = {
              alpha:"α",beta:"β",gamma:"γ",delta:"δ",epsilon:"ε",varepsilon:"ε",zeta:"ζ",eta:"η",
              theta:"θ",vartheta:"ϑ",iota:"ι",kappa:"κ",lambda:"λ",mu:"μ",nu:"ν",xi:"ξ",pi:"π",
              rho:"ρ",sigma:"σ",tau:"τ",upsilon:"υ",phi:"φ",varphi:"φ",chi:"χ",psi:"ψ",omega:"ω",
              Gamma:"Γ",Delta:"Δ",Theta:"Θ",Lambda:"Λ",Xi:"Ξ",Pi:"Π",Sigma:"Σ",Upsilon:"Υ",
              Phi:"Φ",Psi:"Ψ",Omega:"Ω",
              pm:"±",mp:"∓",times:"×",div:"÷",cdot:"⋅",ast:"∗",star:"⋆",circ:"∘",bullet:"∙",
              le:"≤",leq:"≤",ge:"≥",geq:"≥",ne:"≠",neq:"≠",approx:"≈",equiv:"≡",sim:"∼",simeq:"≃",
              cong:"≅",propto:"∝",ll:"≪",gg:"≫",
              infty:"∞",partial:"∂",nabla:"∇",forall:"∀",exists:"∃",nexists:"∄",emptyset:"∅",
              sum:"∑",prod:"∏",coprod:"∐",int:"∫",iint:"∬",iiint:"∭",oint:"∮",
              in:"∈",notin:"∉",ni:"∋",subset:"⊂",subseteq:"⊆",supset:"⊃",supseteq:"⊇",
              cup:"∪",cap:"∩",setminus:"∖",
              to:"→",rightarrow:"→",leftarrow:"←",Rightarrow:"⇒",Leftarrow:"⇐",
              leftrightarrow:"↔",Leftrightarrow:"⇔",mapsto:"↦",uparrow:"↑",downarrow:"↓",
              land:"∧",lor:"∨",lnot:"¬",neg:"¬",oplus:"⊕",otimes:"⊗",perp:"⊥",parallel:"∥",
              angle:"∠",triangle:"△",square:"□",
              ldots:"…",cdots:"⋯",vdots:"⋮",ddots:"⋱",dots:"…",
              langle:"⟨",rangle:"⟩",lceil:"⌈",rceil:"⌉",lfloor:"⌊",rfloor:"⌋",
              hbar:"ℏ",ell:"ℓ",Re:"ℜ",Im:"ℑ",aleph:"ℵ",prime:"′",
              quad:"  ",qquad:"    ",",":" ", ";":" ", "!":"", " ":" "
            };
            const SUP_MAP = {"0":"⁰","1":"¹","2":"²","3":"³","4":"⁴","5":"⁵","6":"⁶","7":"⁷","8":"⁸","9":"⁹",
              "+":"⁺","-":"⁻","=":"⁼","(":"⁽",")":"⁾","n":"ⁿ","i":"ⁱ","x":"ˣ","y":"ʸ","a":"ᵃ","b":"ᵇ",
              "c":"ᶜ","d":"ᵈ","e":"ᵉ","f":"ᶠ","g":"ᵍ","h":"ʰ","j":"ʲ","k":"ᵏ","l":"ˡ","m":"ᵐ","o":"ᵒ",
              "p":"ᵖ","r":"ʳ","s":"ˢ","t":"ᵗ","u":"ᵘ","v":"ᵛ","w":"ʷ","z":"ᶻ","T":"ᵀ"};
            const SUB_MAP = {"0":"₀","1":"₁","2":"₂","3":"₃","4":"₄","5":"₅","6":"₆","7":"₇","8":"₈","9":"₉",
              "+":"₊","-":"₋","=":"₌","(":"₍",")":"₎","a":"ₐ","e":"ₑ","o":"ₒ","x":"ₓ","h":"ₕ","k":"ₖ",
              "l":"ₗ","m":"ₘ","n":"ₙ","p":"ₚ","s":"ₛ","t":"ₜ","i":"ᵢ","j":"ⱼ","r":"ᵣ","u":"ᵤ","v":"ᵥ"};

            function uniScript(content, map) {
              const chars = [...content];
              if (chars.length > 0 && chars.every(c => map[c])) return chars.map(c => map[c]).join("");
              return null;
            }
            function latexToUnicode(tex) {
              let s = tex;
              // \frac{a}{b} → (a)/(b)（簡單內容去括號）
              for (let pass = 0; pass < 6; pass++) {
                let changed = false;
                let out = "", i = 0;
                while (i < s.length) {
                  if (s.startsWith("\\frac", i) || s.startsWith("\\dfrac", i) || s.startsWith("\\tfrac", i)) {
                    const cmdLen = s[i+1] === "f" ? 5 : 6;
                    const a = readGroup(s, i + cmdLen);
                    const b = a ? readGroup(s, a.end) : null;
                    if (a && b) {
                      const wrap = c => /^[\wα-ωΑ-Ω]+$/.test(c) ? c : "(" + c + ")";
                      out += wrap(latexToUnicode(a.content)) + "/" + wrap(latexToUnicode(b.content));
                      i = b.end; changed = true; continue;
                    }
                  }
                  if (s.startsWith("\\sqrt", i)) {
                    const g = readGroup(s, i + 5);
                    if (g) { out += "√(" + latexToUnicode(g.content) + ")"; i = g.end; changed = true; continue; }
                  }
                  out += s[i++];
                }
                s = out;
                if (!changed) break;
              }
              // 上下標
              s = s.replace(/([\^_])\{([^{}]*)\}|([\^_])(\S)/g, (_, b1, g1, b2, c2) => {
                const brace = b1 || b2, content = g1 !== undefined ? g1 : c2;
                const map = brace === "^" ? SUP_MAP : SUB_MAP;
                return uniScript(content, map) ?? (brace + "{" + content + "}");
              });
              // 符號命令（長名優先）
              s = s.replace(/\\([a-zA-Z]+|.)/g, (m, name) => UNI_MAP[name] !== undefined ? UNI_MAP[name] : m);
              s = s.replace(/\\[(),;!: ]/g, " ");
              s = s.replace(/[{}]/g, "");
              s = s.replace(/\\begin\{[^}]*\}|\\end\{[^}]*\}/g, " ");
              s = s.replace(/\\\\/g, " ; ");
              return s.trim();
            }
    """##
}
