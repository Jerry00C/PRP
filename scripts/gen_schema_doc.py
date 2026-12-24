#!/usr/bin/env python3
"""Builds docs/reference/PRP_Data_Schema_and_API.html from the Swift sources.

Data types (persisted models) and the public rule / store API are read straight from Packages/*/Sources, so the page
stays in step with the code. Storage tables, file formats and the change log are written by hand in TEMPLATE below.

    python3 scripts/gen_schema_doc.py
"""
import html, json, os, re, sys, datetime

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PKG = os.path.join(ROOT, "Packages")
OUT = os.path.join(ROOT, "docs", "reference", "PRP_Data_Schema_and_API.html")

# (module label, target folder, files or None = all) — persisted data types
MODELS = [
    ("Health", "PRPHealth/Sources/HealthModel", None),
    ("Health · runtime", "PRPHealth/Sources/HealthRuntime", ["ActiveSession.swift"]),
    ("Finance", "PRPFinance/Sources/FinanceModel", None),
    ("Mind", "PRPMind/Sources/MindModel", None),
    ("Widget", "PRPWidget/Sources/WidgetModel", ["WidgetSnapshot.swift"]),
    ("Account", "PRPAccount/Sources/AccountDomain", None),
]
# public functions
APIS = [
    ("Health", "HealthDomain", "PRPHealth/Sources/HealthDomain"),
    ("Health", "HealthRuntime", "PRPHealth/Sources/HealthRuntime"),
    ("Health", "HealthExchange", "PRPHealth/Sources/HealthExchange"),
    ("Health", "HealthStore", "PRPHealth/Sources/HealthStore"),
    ("Finance", "FinanceDomain", "PRPFinance/Sources/FinanceDomain"),
    ("Finance", "FinanceStore", "PRPFinance/Sources/FinanceStore"),
    ("Mind", "MindDomain", "PRPMind/Sources/MindDomain"),
    ("Mind", "MindStore", "PRPMind/Sources/MindStore"),
    ("Widget", "WidgetBuilder", "PRPWidget/Sources/WidgetBuilder"),
    ("Account", "AccountDomain", "PRPAccount/Sources/AccountDomain"),
    ("Account", "AccountClient", "PRPAccount/Sources/AccountClient"),
]
# Persisted-model files can also hold helpers; these types are not data and are left out.
SKIP_TYPES = {"YouTube"}

TYPE_RE = re.compile(r"^\s*public\s+(?:indirect\s+|final\s+)?(struct|enum|class|protocol)\s+([A-Za-z_][A-Za-z0-9_]*)")
EXT_RE = re.compile(r"^\s*(?:public\s+)?extension\s+([A-Za-z_][A-Za-z0-9_.]*)")
FIELD_RE = re.compile(r"^\s*public\s+(?:private\(set\)\s+)?(?:var|let)\s+(`?[A-Za-z_][A-Za-z0-9_]*`?)\s*:\s*([^={]+?)\s*(?:=\s*([^/{]+?))?\s*(?://\s*(.*))?$")
CASE_RE = re.compile(r"^\s*(?:public\s+)?case\s+(.+)$")
FUNC_RE = re.compile(r"^\s*public\s+(static\s+)?(?:mutating\s+)?func\s+")


def strip_strings(line):
    return re.sub(r'"(?:\\.|[^"\\])*"', '""', line)


def parse(path):
    """Returns (types, funcs) of one Swift file."""
    lines = open(path, encoding="utf-8").read().split("\n")
    types, funcs = [], []
    stack = []          # (name, depth at open, record or None)
    depth = 0
    doc = []
    i = 0
    while i < len(lines):
        raw = lines[i]
        s = raw.strip()
        if s.startswith("///"):
            doc.append(s[3:].strip()); i += 1; continue
        code = strip_strings(raw.split("//")[0] if "//" in raw and not raw.strip().startswith("//") else raw)
        if s.startswith("//"):
            doc = []; i += 1; continue
        m = TYPE_RE.match(raw)
        e = EXT_RE.match(raw) if not m else None
        if m:
            rec = {"kind": m.group(1), "name": m.group(2), "doc": " ".join(doc), "fields": [], "cases": [],
                   "conforms": "", "parent": ".".join(n for n, _, _ in stack)}
            after = raw[m.end():]
            cm = re.match(r"\s*:\s*([^{]+)", after)
            if cm: rec["conforms"] = cm.group(1).strip()
            inline = re.search(r"\{\s*case\s+([^}]+)\}", raw)       # public enum Feel: String { case easy, steady, hard }
            if inline: rec["cases"].append({"text": inline.group(1).strip(), "doc": ""})
            types.append(rec)
            if "{" in code:
                stack.append((m.group(2), depth, rec))
        elif e:
            if "{" in code:
                stack.append((e.group(1), depth, None))
        elif FUNC_RE.match(raw):
            sig = s
            j = i
            while sig.count("(") > sig.count(")") or ("{" not in sig and j + 1 < len(lines) and not sig.endswith(")")
                                                       and "->" not in sig):
                j += 1
                sig += " " + lines[j].strip()
            # Cut at the body brace that follows the balanced parameter list.
            p, bal, cut = sig.index("("), 0, None
            for k in range(p, len(sig)):
                if sig[k] == "(": bal += 1
                elif sig[k] == ")":
                    bal -= 1
                    if bal == 0:
                        rest = sig[k + 1:]
                        b = rest.find("{")
                        cut = k + 1 + (b if b >= 0 else len(rest))
                        break
            sig = re.sub(r"\s+", " ", sig[:cut]).strip()
            sig = re.sub(r"^public\s+", "", sig)
            owner = ".".join(n for n, _, _ in stack)
            funcs.append({"owner": owner, "sig": sig, "doc": " ".join(doc), "line": i + 1})
            # count braces over the lines consumed by the signature
            for k in range(i, j + 1):
                c = strip_strings(lines[k])
                depth += c.count("{") - c.count("}")
            while stack and depth <= stack[-1][1]:
                stack.pop()
            doc = []; i = j + 1; continue
        elif stack and stack[-1][2] is not None and depth == stack[-1][1] + 1:
            rec = stack[-1][2]
            fm = FIELD_RE.match(raw)
            if fm and rec["kind"] in ("struct", "class"):
                name, typ, default, comment = fm.groups()
                rec["fields"].append({"name": name.strip("`"), "type": typ.strip(), "default": (default or "").strip(),
                                      "doc": " ".join(doc + ([comment.strip()] if comment else []))})
            elif rec["kind"] == "enum":
                cm = CASE_RE.match(raw)
                if cm and not s.startswith("case let") and "switch" not in s and ":" not in cm.group(1).split("(")[0]:
                    body = cm.group(1).split("//")[0].strip()
                    comment = raw.split("//", 1)[1].strip() if "//" in raw else ""
                    rec["cases"].append({"text": body, "doc": " ".join(doc + ([comment] if comment else []))})
        depth += code.count("{") - code.count("}")
        while stack and depth <= stack[-1][1]:
            stack.pop()
        if s:
            doc = []
        i += 1
    return types, funcs


def files(folder, only):
    d = os.path.join(PKG, folder)
    names = only or sorted(f for f in os.listdir(d) if f.endswith(".swift"))
    return [(n, os.path.join(d, n)) for n in names]


def build():
    models = []
    for label, folder, only in MODELS:
        for name, path in files(folder, only):
            ts, _ = parse(path)
            for t in ts:
                if t["name"] in SKIP_TYPES: continue
                if t["kind"] in ("struct", "class") and not t["fields"]: continue
                if t["kind"] == "enum" and not t["cases"]: continue
                t["module"] = label
                t["file"] = os.path.relpath(path, ROOT)
                models.append(t)
    apis = []
    for label, target, folder in APIS:
        for name, path in files(folder, None):
            _, fs = parse(path)
            for f in fs:
                f["module"] = label; f["target"] = target
                f["file"] = os.path.relpath(path, ROOT)
                apis.append(f)
    return models, apis


def main():
    models, apis = build()
    data = json.dumps({"models": models, "apis": apis}, ensure_ascii=False).replace("</", "<\\/")
    page = TEMPLATE.replace("/*DATA*/null", data).replace("{{DATE}}", datetime.date.today().isoformat()) \
        .replace("{{NMODELS}}", str(len(models))).replace("{{NAPIS}}", str(len(apis)))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    open(OUT, "w", encoding="utf-8").write(page)
    print(f"{os.path.relpath(OUT, ROOT)}: {len(models)} types, {len(apis)} functions")


TEMPLATE = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "schema_doc_template.html"), encoding="utf-8").read()

if __name__ == "__main__":
    main()
