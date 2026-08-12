---
name: tess-ingestor
description: 'Implement a new TeSS event or material ingestor by scraping a website. Use when asked to add, implement, create, or write an ingestor, scraper, or event importer for a new website or data source. Covers ingestor class, unit test with stubbed HTML, a live-network test against a known event or material, optional pan-training-ansible deployment wiring, and optionally handing off to a metadata heuristics skill when the source lacks useful metadata fields directly.'
argument-hint: 'URL or name of the website to scrape'
---

# TeSS Ingestor Implementation

## When to Use
- "Implement an ingestor for X"
- "Add a scraper/importer for events or materials from Y"
- "Write an ingestor similarly to the HMC / Lightsources one"

## Conventions

| Concern | Rule |
|---|---|
| Location | `lib/ingestors/<key>_ingestor.rb` |
| Module | `module Ingestors; class <Name>Ingestor < Ingestor` |
| Test location | `test/unit/ingestors/<key>_ingestor_test.rb` |
| key | `snake_case` string, also used as `method:` in source config |
| category | `:events` or `:materials` depending on the content type |

See [file templates](./reference.md).

---

## Procedure

### 1. Inspect the Target Page

Fetch the live page with Nokogiri (Rails runner or a quick script) and print the raw HTML around a known entry to identify the repeating container, and where the title, URL, date/description fields live within it.

### 2. Create the Ingestor

File: `lib/ingestors/<key>_ingestor.rb`

- `self.config` — returns `key:`, `title:`, `category:`, `user_agent:`
- `read` — entry point; delegates to `process_page`, rescues top-level exceptions
- `process_page` — iterates the repeating selector, calls `build_event` / `build_material`, rescues per-entry `StandardError`
- `build_event` / `build_material` — extracts fields, validates required ones, returns an `OpenStruct`; pushes a skip message and returns `nil` when required fields are missing. Do not assume event-only fields such as `source`, `start`, `end`, `online`, or `event_types` apply to materials.

Use `add_event` or `add_material` to accumulate results.

### 3. Create the Unit Tests

File: `test/unit/ingestors/<key>_ingestor_test.rb`

Two tests are required:

**Test 1 – stubbed HTML parser** (no network): stub `open_url` with `StringIO.new(html)` around a minimal inline HTML fixture. Assert parsed count, key field values, and that the skip message appears for any broken/incomplete entry.

**Test 2 – live network test** (guarded by `with_net_connection`): read the real URL, find a known stable entry by exact title+url, assert category-appropriate fields and a concrete phrase from its description, call `ingestor.write` and assert persistence in the matching model (`Event` or `Material`).

Use `setup` / `teardown` with `mock_timezone` / `reset_timezone`.

### 4. Validate

```bash
bundle exec rails test test/unit/ingestors/<key>_ingestor_test.rb
```

### 5. Optional: Register in pan-training-ansible

If a sibling `pan-training-ansible` repository exists and the user opts in to deployment wiring after the ingestor is finished:

- copy the scraper file into `../pan-training-ansible/roles/tess/files/scrapers/`
- extend `Add custom scrapers` in `../pan-training-ansible/roles/tess/tasks/main.yml`
- extend `Set list of enabled scrapers` in `../pan-training-ansible/roles/tess/tasks/main.yml`

Treat this as an explicit opt-in follow-up step, not the default outcome of every ingestor task. If deployment was not already opted in, offer it after the ingestor implementation is complete.

### 6. Optional: Extend with Heuristic Metadata

If the ingestor works but the source does not expose enough useful metadata directly, offer a follow-up pass using the `tess-ingestor-metadata-heuristics` skill.

Use that skill to add conservative inferred metadata such as:
- `resource_type`
- `difficulty_level`
- `keywords`
- `scientific_topics` when they can be mapped safely to supported EDAM or PaNET terms
- other classification fields only when the repo supports them and the source text gives a stable signal

This should remain an explicit follow-up step after the base ingestor is working, just like the optional ansible integration.

---

## Key Examples in this Repo

| Ingestor | File |
|---|---|
| HMC Training Events (HTML card scraping) | `lib/ingestors/hmc_training_event_ingestor.rb` |
| Lightsources Events (CSS class-based, with venue) | `lib/ingestors/lightsources_event_ingestor.rb` |
