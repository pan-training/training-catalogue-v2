---
name: pan-material-scientific-topics
description: 'Review PaN-Training materials for missing scientific topics and produce a curated list of PaNET scientific_topic additions plus a Rails console update script. Use when asked to inspect materials.json, identify likely missing PaNET topics, validate suggested ontology labels, prepare manual-review URLs, or generate a slug-based Rails console script that adds scientific_topics without removing existing ones. Focuses on PaNET-first matching for photon, neutron, imaging, scattering, diffraction, spectroscopy, crystallography, and related experimental-technique materials.'
argument-hint: 'materials feed URL, material subset, or source description'
---

# PaN-Training Scientific Topic Review

## When to Use
- "Check PaN-Training materials for missing scientific topics"
- "Look through materials.json and suggest PaNET topics"
- "Prepare a Rails console script to add scientific topics"
- "Find materials with empty scientific_topics and classify them"
- "Review PaN materials against the PaNET ontology"

## Goal

Review PaN-Training materials, find records whose metadata is missing likely `scientific_topics`, map those records conservatively to valid PaNET ontology labels, and produce:
- a manually reviewable list keyed by public PaN-Training material URLs
- a Rails console data structure for batch updates
- a Rails console script that looks up materials by slug and adds new scientific topics without removing existing ones

This skill is PaNET-first. EDAM can be used as a fallback only when the material is clearly outside the PaNET technique space and the user explicitly wants broader ontology coverage.

## Conventions

| Concern | Rule |
|---|---|
| Primary ontology | Prefer `Panet::Ontology.instance` |
| Scope filter | Start with materials whose `scientific_topics` are empty or clearly incomplete |
| Evidence source | Use `title` and `description` first; treat URL path segments and source labels as secondary evidence |
| Matching style | Use explicit, reviewable rules; prefer specific technique matches before generic ones |
| Public URL handling | Keep public PaN-Training URLs in the review list for humans |
| Material lookup | In console scripts, extract slug from public URL and find by `slug`, not by `url` |
| Update behavior | Add missing topics only; do not remove existing topics |
| Confidence | Exclude broad landing pages and generic catalogue pages from the final batch unless the user explicitly wants them |

## Recommended Procedure

### 1. Load the Source Set

Fetch the material feed the user cares about, usually a JSON endpoint such as:

```text
https://pan-training.eu/materials.json?per_page=1000
```

Inspect the feed shape before classifying. Confirm at least:
- the title field
- the public PaN-Training URL field
- the description field
- the `scientific_topics` array

### 2. Filter Candidates

Prefer a conservative first pass:
- include materials where `scientific_topics` is empty
- optionally include materials where the current topics are obviously generic or missing a clear PaNET technique, but only if the user asks for that broader review

Do not start by classifying the whole catalogue if the task is specifically about missing metadata.

### 3. Extract Technique Signals Flexibly

Keep term extraction flexible so the skill continues to work as new materials are added.

Preferred evidence sources in order:
1. title
2. description
3. stable keywords in the public material URL slug
4. source-specific category or subtitle text if already present in the feed

Do not hardcode the workflow to current PAN providers only. The extraction logic should tolerate new series names, new beamline families, and new training collections.

### 4. Use Specific-Before-General Matching

Match precise technique phrases before broader categories.

Examples of useful precedence:
- `small angle neutron scattering` before `neutron scattering`
- `neutron reflectometry` before `reflectometry`
- `neutron diffraction` before `diffraction`
- `ambient pressure x-ray photoelectron spectroscopy` before `photoemission spectroscopy`
- `x-ray fluorescence spectroscopy` before `x-ray fluorescence`
- `soft x-ray imaging` before `imaging`

Use exact ontology-valid labels where possible.

### 5. Keep the PaNET Mapping Flexible

Do not encode a closed list of source phrases tied to a single current dataset.

Instead, use rule groups such as:
- scattering family
- diffraction family
- imaging and microscopy family
- spectroscopy family
- crystallography family
- reflectometry family
- photon and neutron modality cues

Then map the strongest matched concept to the most specific valid PaNET label available.

This keeps the skill useful when new material types appear, such as additional FEL, synchrotron, neutron, muon, or beamline-specific content.

### 6. Validate Labels Against the Local PaNET Ontology

Before presenting a suggested topic, verify the label exists in the local ontology file or resolves through the application ontology layer.

Preferred validation methods:
- check the ontology file in `config/ontologies/PaNET.owl`
- or resolve via `Panet::Ontology.instance`

If a likely phrase is not an exact valid label, normalize it to the closest valid PaNET label rather than inventing a new one.

Example:
- if the inferred phrase is `neutron imaging` but the ontology uses the broader valid label `imaging`, use `imaging`

### 7. Prune the Candidate Set

Before generating the final list, remove weak matches such as:
- broad portal landing pages
- collection overview pages
- generic learning platform pages
- entries where the only match is a very broad label unsupported by technique-specific evidence

If uncertain, prefer omission over speculative classification.

### 8. Produce the Manual Review List

Return a review list using the public PaN-Training material URL, not the remote source URL.

For each item include at least:
- public material URL
- suggested PaNET label

Optionally include:
- title
- a short reason such as the matched phrase or technique cue

### 9. Produce the Rails Console Update Payload

The update payload should keep the public URL for manual checking, for example:

```ruby
updates = [
  {
    url: "https://pan-training.eu/materials/example-material",
    topics: ["neutron reflectometry"]
  }
]
```

### 10. Produce the Rails Console Script

The script should:
- extract the material slug from the public PaN-Training URL
- find the material by `slug`
- resolve new terms through `Panet::Ontology.instance` first
- merge new terms with existing `scientific_topics`
- save only if something changed

Preferred pattern:

```ruby
require "uri"

def slug_from_pan_training_url(url)
  URI.parse(url).path.split("/").reject(&:empty?).last
end

updates.each do |entry|
  slug = slug_from_pan_training_url(entry[:url])
  material = Material.find_by!(slug: slug)

  existing_topics = material.scientific_topics.to_a
  existing_uris = existing_topics.map(&:uri)

  new_terms = entry[:topics].filter_map do |label|
    Panet::Ontology.instance.scoped_lookup_by_name_or_synonym(label, EDAM.topics)
  end

  merged_terms = (existing_topics + new_terms).uniq { |term| term.uri }
  next if merged_terms.map(&:uri).sort == existing_uris.sort

  material.scientific_topics = merged_terms
  material.save!
end
```

Only add an EDAM fallback when the user explicitly wants it or when the material is clearly outside PaNET coverage.

## Practical Guidance for This Repo

- `Material` includes ontology-backed `scientific_topics` via `has_ontology_terms`.
- Topic assignment can be done through the model association rather than manual join table inserts.
- Public PaN-Training material URLs are suitable for human review, but not for `Material.find_by!(url: ...)` because the model `url` field stores the remote source URL.
- The `materials` table has its own `slug` column; use that for console lookup.
- Existing scientific topics must be preserved when adding new ones.

## Recommended Output Shape

When the user asks for a final deliverable, prefer this order:
1. concise explanation of the rules used
2. curated URL -> PaNET topic list for manual review
3. `updates = [...]` Ruby payload
4. slug-based Rails console script that merges topics without deleting existing ones

## Anti-Patterns

Avoid:
- assigning labels that do not resolve in PaNET
- replacing existing topics with the new list
- using the model `url` field to find a material from the public PaN-Training page URL
- relying only on one current provider’s naming scheme
- overusing broad fallback labels when a precise PaNET term is available
- classifying broad landing pages as if they were technique-specific materials

## Validation Checklist

Before finalizing:
- confirm every suggested label resolves in PaNET
- confirm the review list uses public PaN-Training URLs
- confirm the script extracts slug from the public URL
- confirm the script preserves existing scientific topics
- confirm the final candidate list excludes weak or overly broad matches unless requested