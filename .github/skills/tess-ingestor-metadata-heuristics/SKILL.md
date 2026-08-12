---
name: tess-ingestor-metadata-heuristics
description: 'Extend an existing TeSS ingestor with heuristic metadata when the source does not provide all fields directly. Use when asked to add inferred material or event metadata such as content type, difficulty level, keywords, scientific topics, audiences, or similar classification fields based on titles, descriptions, URLs, or file paths. Covers curated rule-based extraction, ontology-safe and dictionary-safe values, test updates, and validation against live output quality.'
argument-hint: 'Path or name of the ingestor to extend'
---

# TeSS Ingestor Metadata Heuristics

## When to Use
- "Add metadata heuristics to this ingestor"
- "Infer keywords / difficulty / content type / scientific topics from the scraped data"
- "The source does not expose enough metadata directly"
- "Enrich the ingested materials or events with better classification"

## Goal

Add metadata fields only when there is a stable basis for inference from already-scraped text such as title, description, URL, repository path, venue text, or category labels already present on the source page.

Prefer small, explicit, reviewable rules over broad or opaque extraction.

## Conventions

| Concern | Rule |
|---|---|
| Heuristic style | Use explicit rule-based methods, not generic token mining |
| Keyword strategy | Use a curated hardcoded list of domain terms and add them conditionally |
| Field values | Emit repository-valid values only; check dictionaries/enums already used in the app |
| Fallbacks | Use conservative defaults like `notspecified` rather than guessing |
| Scope | Derive from already available text; do not add network-heavy metadata lookups unless requested |
| Validation | Check both tests and sampled live output to ensure the metadata is useful rather than noisy |

## Recommended Procedure

### 1. Inspect the Current Output

Run the ingestor locally and inspect a representative sample of parsed records before editing.

Look for:
- repeated terms in titles and descriptions
- stable path segments or URL markers
- existing source labels that can map to TeSS metadata fields
- obvious noise that should not become metadata

### 2. Check the Target Field Constraints

Before adding a field, inspect the repo for the accepted shape and vocabulary.

Typical material fields in this repo:
- `resource_type` as an array of dictionary keys
- `difficulty_level` as a single dictionary key such as `notspecified`, `beginner`, `intermediate`, `advanced`
- `keywords` as an array with concise, human-meaningful labels
- `scientific_topics` as ontology-backed terms, not free text

Do not invent new enum values or ontology terms without confirming the repository support first.

### 2a. Handle Ontology-backed Scientific Topics Carefully

If you want to populate `scientific_topics` heuristically:
- inspect the ontology support in the repo, not just the field name
- map only to supported ontology labels or URIs that the application can resolve
- prefer a curated mapping from source phrases to ontology terms

In this repo, `scientific_topics` supports both EDAM and PaNET. Choose the ontology based on topic fit: EDAM for biology, bioinformatics, and broader life-science subjects; PaNET for photon, neutron, physics, and experimental-technique subjects. You can find the ontology RDF files on config/ontologies.

### 3. Add Focused Heuristic Methods

Add small helper methods near the ingestor logic, for example:
- `detect_content_type(...)`
- `detect_difficulty_level(...)`
- `extract_keywords(...)`
- `detect_scientific_topics(...)`

Each method should:
- derive from a narrow set of input fields
- use clear conditional rules
- return conservative values when signals are weak

For ontology-backed fields, return labels or URIs in the format the receiving model already accepts, and verify they resolve.

### 4. Prefer Curated Keywords Over Token Scanning

Do not generate keywords by scanning arbitrary words from descriptions.

Instead:
- define a hardcoded list of potentially relevant domain keywords
- match them conditionally against the title, description, URL, or file path
- deduplicate the result

Good examples:
- product or service names
- domain standards or APIs
- stable technical concepts strongly represented in the content

Bad examples:
- adjectives from marketing copy
- generic verbs like "using" or "learn"
- arbitrary fragments from filenames

### 5. Keep the Heuristics Local and Explainable

Prefer a few explicit regex or substring checks over complex scoring systems.

If a rule is hard to justify from the source text, do not add it.

For scientific topics especially, avoid broad concept inflation. One or two clearly supported ontology terms is better than a long speculative list.

### 6. Update Tests

Extend the ingestor unit test to assert metadata on at least:
- one representative normal entry
- one entry that exercises a more specific heuristic branch if available

If adding scientific topics, assert the expected resolved topic labels or URIs in the same way the model stores them.

For live tests, assert only stable metadata that is unlikely to drift.

### 7. Validate Live Quality

After the tests pass, inspect a live sample and answer two questions:
- Are the generated keywords meaningful for most entries?
- Are there genuinely different metadata values across the ingested set where expected?

If the output is noisy, shrink the rule set rather than widening stopword logic.

## Validation Checklist

Run the ingestor test file:

```bash
bundle exec rails test test/unit/ingestors/<key>_ingestor_test.rb
```

Then inspect live samples with a Rails runner and look at the generated metadata for a handful of records.

## Practical Guidance from This Repo

- Material metadata heuristics worked well when based on title, description, URL, and repository file path.
- Curated keyword rules were better than generic token extraction.
- Difficulty should fall back to `notspecified` when the signal is weak.
- Content type should use existing TeSS material type keys only.
- Scientific topics should be mapped conservatively to ontology terms the app actually resolves; in this repo that includes both EDAM and PaNET, so choose the ontology that best matches the subject domain.

## Optional Follow-up

If the user also wants deployment wiring and a sibling `pan-training-ansible` repo exists, sync the updated scraper there only after the local implementation and validation are complete.