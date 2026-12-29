"""Offline editorial projection. No database, network, file IO or publication rights.

Supply a private working library and explicit selections in trusted editorial
memory only. Never send the inputs to Atlas, Git, logs or CI. Output is an
unapproved, partial graph for review. It has no availability or approval fields.
"""
from urllib.parse import urlsplit


def project(library, selection):
    refs = library["subject_references"]
    sources = refs["sources"]
    bio = library["biological_operation_coverage"]["source_records"]
    concepts = library["concepts"]
    nodes, terms, edges, paths = {}, [], [], []
    for field in ("subjects", "pages", "charts", "pairs", "pathways"):
        values = selection[field]
        if not isinstance(values, list) or len(values) != len(set(values)):
            raise ValueError("Expected distinct selected IDs")
    allowed = set(selection["subjects"])
    if not allowed or not allowed.issubset(concepts):
        raise ValueError("Choose existing subject identities")

    def clean(text):
        if not isinstance(text, str) or not text.strip():
            raise ValueError("Missing editorial text")
        return text.strip()

    def put(key, label, description=None):
        if key in nodes:
            raise ValueError("Duplicate identity")
        nodes[key] = dict(id=key, label=clean(label), children=[])
        if description:
            nodes[key]["description"] = clean(description)

    def edge(parent, child):
        if parent == child or child not in nodes or parent not in nodes:
            raise ValueError("Invalid destination")
        if child not in nodes[parent]["children"]:
            edges.append((parent, child, len(nodes[parent]["children"])))
            nodes[parent]["children"].append(child)

    def subject(key):
        if key not in allowed:
            raise ValueError("Reference outside selected subjects")
        return "term:" + clean(key)

    def citation(key):
        if key in sources:
            name, url = sources[key]["title"], sources[key]["url"]
        else:
            name, url = bio[key]["source_label"] + " · " + key, bio[key]["source_url"]
        parsed = urlsplit(url)
        if parsed.scheme != "https" or not parsed.hostname or parsed.username or parsed.password:
            raise ValueError("Invalid citation")
        return clean(name), url

    def describe(row):
        if not row["sources"]:
            raise ValueError("Missing attribution")
        return clean(row["summary"]) + " — " + " · ".join(
            citation(k)[0] for k in row["sources"])

    put("master", "Master chart")
    for category in library["master_categories"]:
        put("category:" + category, category)
        edge("master", "category:" + category)
    for key in sorted(allowed):
        item = concepts[key]
        put(subject(key), item["label"])
        terms.append(dict(id=subject(key), aliases=[clean(x) for x in item.get("aliases", [])]))
    for key in selection["charts"]:
        group, title = key.split("/", 1)
        parents = library["master_categories"] if group == "Universal" else [group]
        members = [x for x in library["charts"][key] if x in allowed]
        if not members:
            raise ValueError("Empty selected chart")
        put("chart:" + key, title)
        for category in parents:
            edge("category:" + category, "chart:" + key)
        for member in members:
            edge("chart:" + key, subject(member))

    selected_pages = set(selection["pages"])
    selected_pairs = set(selection["pairs"])
    used_sections = set()
    cited = set()

    def populate(node_id, row):
        nodes[node_id]["description"] = describe(row)
        refs_used = list(row["sources"])
        for key in row.get("sections", []):
            used_sections.add(key)
            part = refs["sections"][key]
            if part["kind"] not in ("section", "lens"):
                raise ValueError("Unexpected section kind")
            section = part["kind"] + ":" + key
            if section not in nodes:
                put(section, part["label"], describe(part))
                for target in part["targets"]:
                    edge(section, subject(target))
            edge(node_id, section)
            refs_used.extend(part["sources"])
        for key in dict.fromkeys(refs_used):
            cited.add(key)
            source = "source:" + key
            if source not in nodes:
                put(source, *citation(key))
            edge(node_id, source)

    for key in selection["pages"]:
        populate(subject(key), refs["pages"][key])
    for key in selection["pairs"]:
        pair = refs["pairs"][key]
        if len(pair["ends"]) != 2 or len(set(pair["ends"])) != 2:
            raise ValueError("Comparison needs two distinct subjects")
        node = "comparison:" + key
        put(node, pair["label"])
        for end in pair["ends"]:
            edge(subject(end), node)
        populate(node, pair)
    for key in selection["pathways"]:
        path = refs["pathways"][key]
        dest = [subject(x) for x in path["targets"]]
        if not dest or len(set(dest)) != len(dest):
            raise ValueError("Invalid pathway")
        paths.append(dict(id="route:" + key, label=clean(path["label"]),
                          aliases=[clean(x) for x in path["aliases"]], destinationIds=dest))
    if len({p["id"] for p in paths}) != len(paths):
        raise ValueError("Duplicate pathway")
    reached, todo = set(), ["master"]
    while todo:
        key = todo.pop()
        if key not in reached:
            reached.add(key)
            todo.extend(nodes[key]["children"])
    # Editorial coverage only. A missing comparison is not evidence of a link.
    coverage = dict(
        missingPages=sorted(allowed - selected_pages),
        missingCategories=[k for k, v in nodes.items()
                           if k.startswith("category:") and not v["children"]],
        missingComparisons=sorted(k for k, v in refs["pairs"].items()
                                  if set(v["ends"]) <= allowed and k not in selected_pairs),
        sectionCount=len(used_sections), sourceCount=len(cited),
        subjectCount=len(allowed), pairCount=len(selected_pairs))
    return dict(reviewOnly=True, coverage=coverage, rootId="master", nodes=list(nodes.values()),
                terms=terms, pathways=paths, orderedEdges=edges,
                searchOnly=sorted(set(nodes) - reached))


def review_changes(draft, previous=None):
    """Compare review output with a trusted prior graph supplied in memory.

    Output stays in private editorial custody. Never a receipt or write command.
    Includes ordering of destinations, child links, aliases and citations.
    """
    if draft.get("reviewOnly") is not True:
        raise ValueError("Expected an editorial draft")
    if previous is not None and draft["rootId"] != previous["rootId"]:
        raise ValueError("Different roots require explicit reconciliation")

    def index(items):
        result = {obj["id"]: obj for obj in items}
        if len(result) != len(items):
            raise ValueError("Duplicate graph identity")
        return result

    def compare(field):
        old = index(previous[field]) if previous is not None else {}
        new = index(draft[field])
        return dict(
            additions=[new[k] for k in sorted(new.keys() - old.keys())],
            outsideSelection=sorted(old.keys() - new.keys()),
            changes=[dict(id=k, before=old[k], after=new[k])
                     for k in sorted(old.keys() & new.keys()) if old[k] != new[k]])

    changes = {key: compare(key) for key in ("nodes", "terms", "pathways")}
    coverage = draft["coverage"]
    needs_attention = [field for field in ("missingPages", "missingCategories",
                                             "missingComparisons") if coverage[field]]
    if draft["searchOnly"]:
        needs_attention.append("searchOnly")
    if any(delta["outsideSelection"] for delta in changes.values()):
        needs_attention.append("partialScope")
    return dict(reviewOnly=True, changes=changes, coverage=coverage,
                searchOnly=draft["searchOnly"], attention=needs_attention,
                baselineProvided=previous is not None)


def publication_preflight(draft, previous=None):
    """Private review checklist only. No authorization, receipt, or publication."""
    changes = review_changes(draft, previous)
    blockers = list(changes["attention"])
    blockers.extend(draft["coverage"].get("resolutionIssues", []))
    if previous is None:
        blockers.append("baselineOrExplicitFirstEditionReviewRequired")
    nodes = {n["id"]: n for n in draft["nodes"]}
    terms = {t["id"] for t in draft["terms"]}
    incoming = {k: set() for k in nodes}
    expected = []
    for key, node in nodes.items():
        children = node["children"]
        if len(set(children)) != len(children):
            blockers.append("duplicateDestinations")
        for pos, child in enumerate(children):
            if child not in nodes or child == key:
                blockers.append("invalidDestination")
                continue
            incoming[child].add(key)
            expected.append((key, child, pos))
    if sorted(expected) != sorted(tuple(e) for e in draft["orderedEdges"]):
        blockers.append("orderingMismatch")
    if not terms.issubset(nodes):
        blockers.append("missingTermNode")
    if any(set(route["destinationIds"]) - terms for route in draft["pathways"]):
        blockers.append("unknownPathwaySubject")
    for key, node in nodes.items():
        if key.startswith("comparison:") and (len(incoming[key]) != 2 or
                                               not incoming[key] <= terms):
            blockers.append("ambiguousComparison")
        if key in terms or key.startswith("comparison:"):
            if not node.get("description") or not any(
                    k.startswith("source:") for k in node["children"]):
                blockers.append("missingOverviewOrCitation")
    if "action:address" not in nodes:
        blockers.append("resolutionGraphRequiresSeparateAssembly")
    return dict(reviewOnly=True, issues=sorted(set(blockers)), changes=changes,
                manualReview=["source rights and attribution", "framework boundaries",
                              "private information exclusion", "complete approved graph",
                              "founder authority and exact release scope"])


def editorial_gap_catalog(library, selection, expected_sections):
    """Return eligible coverage gaps, never events, searches or practitioner data.

    Section expectations are editorial and subject-specific. Use stable codes
    only. Do not derive a relationship from absence or log free-text queries.
    """
    refs = library["subject_references"]
    selected = set(selection["subjects"])
    pages = set(selection["pages"])
    if not selected.issubset(library["concepts"]) or not pages <= selected:
        raise ValueError("Unknown subject")
    gaps = []
    for subject in sorted(selected):
        if subject not in pages or subject not in refs["pages"]:
            gaps.append((subject, "page"))
            continue
        present = set(refs["pages"][subject].get("sections", []))
        expected = set(expected_sections.get(subject, []))
        if not expected.issubset(refs["sections"]):
            raise ValueError("Unregistered section code")
        gaps.extend((subject, code) for code in sorted(expected - present))
    return dict(reviewOnly=True, missing=gaps)


def assemble_resolution(draft, library, graph, selected_ids):
    """Add independent review roots in memory. Never serialize source wording."""
    from copy import deepcopy
    if draft.get("reviewOnly") is not True or graph["status"] != "reviewOnly":
        raise ValueError("Private review only")
    ids = [m["id"] for m in library["modalities"]]
    chosen = list(selected_ids)
    if (not chosen or len(set(chosen)) != len(chosen) or not set(chosen) <= set(ids)
            or ids != [m["id"] for m in graph["modalities"]]
            or len(set(ids)) != len(ids)):
        raise ValueError("Reconcile modality identities and selection")
    out = deepcopy(draft)
    seen = {n["id"] for n in out["nodes"]}
    issues = ["modalityEditorialReview", "canonicalOperationReview", "passageEditionReview"]
    if set(chosen) != set(ids):
        issues.append("partialModalitySelection")
    out["coverage"]["resolutionIssues"] = issues

    def add(key, label, children=()):
        if key in seen or not isinstance(label, str) or not label.strip():
            raise ValueError("Duplicate or missing review node")
        seen.add(key)
        out["nodes"].append(dict(id=key, label=label.strip(), children=list(children)))
        out["orderedEdges"].extend((key, child, i) for i, child in enumerate(children))
        return key

    actions, citations = [], {}
    charts = library["application_charts"]
    if set(charts) - {m["label"] for m in graph["modalities"]}:
        raise ValueError("Unmapped source chart")
    for row in graph["modalities"]:
        mid = row["id"]
        if mid not in chosen:
            continue
        if charts.get(row["label"], []) != [o["source"] for o in row["options"]]:
            raise ValueError("Source chart changed")
        choices = []
        for i, option in enumerate(row["options"], 1):
            kind = option["kind"]
            if kind not in ("field", "application"):
                raise ValueError("Unknown choice")
            links = []
            ref = option.get("citation")
            if ref:
                if ref not in citations:
                    citations[ref] = add(f"citation:{mid}-{i}", ref)
                links.append(citations[ref])
            choices.append(add(f"{kind}:{mid}-{i}", option["label"], links))
        actions.append(add("action:" + mid, row["label"], choices))
    add("action:address", "Resolve", actions)
    resources = []
    if citations:
        resources.append(add("resource:passages", "Scripture references", citations.values()))
    add("resource:resolution", "Explore resources", resources)
    return out
