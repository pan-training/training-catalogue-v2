# Customization

TeSS can be customized and configured in a variety of ways to suit the needs of your deployment.

## General configuration

General TeSS settings are configured in `config/tess.yml`. Examples of settings include:
- `base_url` - The base URL that this TeSS instance is deployed at. Used to generate full URLs in emails etc.
- `contact_email` - The address to which support requests should be sent.
- `site` - Various options for customizing the name and logo of this TeSS instance.
- `feature` - Enable/disable types of resource (Event, Material etc.).
- `feature` > `disabled` - Hide various fields.

Secure settings such as database credentials, API keys, email settings etc. can be configured in `config/secrets.yml`.

## Terminology widgets

When TSS is enabled, the event, material, learning path and workflow forms offer a **Keywords** picker that searches the entire configured terminology service and accepts free text. TeSS routes recognized topics and operations to their own lists when those fields are available. **Scientific Topics** and **Operations** can also have their own TSS pickers, restricted to descendants of their configured root terms. Existing tags remain visible and removable in their respective groups.

Autocomplete suggestions hide the widget's colored entity-type dots.

Scientific topics on resource pages can show additional term metadata (description, synonyms, IRI and ontology information) in a hover card, using the [TS4NFDI Terminology Service Suite](https://github.com/ts4nfdi/terminology-service-suite) widget library.

This is configured under `tss_widgets` in `config/tess.yml`:

```yml
  tss_widgets:
    enabled: true
    api: 'https://api.terminology.tib.eu/api/'
    collection_id: 'https://w3id.org/ts4nfdi/collection/ea173467-aeda-47d2-bda2-aace2feae246'
    ontology_id: 'edam'
    ontology_ids:
      'http://purl.org/pan-science/PaNET/': 'panet'
    scientific_topics:
      allChildrenOf:
        - 'http://purl.org/pan-science/PaNET/PaNET00001'
        - 'http://edamontology.org/topic_0003'
    operations:
      allChildrenOf: 'http://edamontology.org/operation_0004'
    tabs:
      - synonyms
      - hierarchy
    entity_type: 'term'
    use_legacy: true
    ontology_url: 'https://www.ebi.ac.uk/ols4/ontologies/'
```

- `enabled` - Enable topic hover cards and TSS autocomplete on forms. Defaults to `false`.
- `api` - An OLS3/OLS4-compatible API. The default points at EBI's OLS4, which hosts EDAM. PaNET is hosted by the TIB terminology service (`https://api.terminology.tib.eu/api/`).
- `collection_id` - Optional TSS collection IRI. When set, the pickers and hover cards send it to the API as the `collectionId` parameter (e.g. `collectionId=https://w3id.org/ts4nfdi/collection/...`), restricting terminology lookups to that collection. Leave blank to search the whole terminology service.
- `ontology_id` - Ontology identifier used for term lookups (EDAM by default).
- `ontology_ids` - Optional mapping of term URI prefixes to ontology identifiers. Hover cards use the matching identifier or fall back to `ontology_id`.
- `scientific_topics.allChildrenOf` and `operations.allChildrenOf` - Root IRIs for the two dedicated pickers. Use one IRI, a comma-separated string, or a YAML list. TeSS sends multiple roots as a single comma-separated `allChildrenOf` parameter. A field without roots keeps its standard autocomplete. The example covers PaNET techniques and EDAM topics, and EDAM operations.
- `tabs` - Tabs shown in the term hover card. Defaults to `synonyms` when omitted; set it to an empty list to show only the term summary. Valid ids are `synonyms`, `hierarchy`, `crossref`, `ontology`, `graphview`, `depiction`, `entityinfo` and `entityrelations`. A comma-separated string (`'synonyms,hierarchy'`) works too. The widget renders enabled tabs in its own fixed order, regardless of the order in this list.
- `entity_type` - Entity type passed to the widget (`term` for ontology classes).
- `use_legacy` - Use OLS3-style endpoints for term details (`true` for the EBI OLS4 instance). The TSS autocomplete uses the API's `/select` endpoint.
- `ontology_url` - Base URL used when navigating to an ontology from the widget.

Tab names are translated under `tss_widgets.tabs` in the locale files (`config/locales/en.yml`), so they follow the request language and can be overridden by adding the same keys to a file in `config/locales/overrides/`. The `ontology` name may contain placeholders that are filled in per term: `{ontology_id}` (as configured), `{ontology_code}` (uppercased), `{iri}` or `{entity_type}`. For example:

```yml
en:
  tss_widgets:
    tabs:
      synonyms: 'Synonyms'
      ontology: 'About {ontology_code}'
```

The widget bundle is installed with yarn (`@ts4nfdi/terminology-service-suite-js`) and served through the asset pipeline. It loads when an editing form needs the picker or when a user first opens a hover card. The separate form controls remain available when TSS is disabled or the widget fails to load. If the API is unreachable, the original topic links still work.

## Styles

TeSS' UI is built on [Bootstrap 3](https://getbootstrap.com/docs/3.4/). 
To customize the appearance of TeSS, you can either select one of the pre-made themes, or create your own. 

### Switching theme

To change the site default theme, edit your `config/tess.yml` config file and change (or add if not present) 
the `default_theme` variable under the `site` section to reference one of the configured themes 
(listed under the `themes` section in `config/tess.yml` or `config/tess.example.yml`):

```yml
default: &default
  # ...
  site:
    # ...
    default_theme: green
```

### Creating your own theme

1. Go into the themes folder (`app/assets/stylesheets/themes`) and make a copy of the default theme file (`default.scss`).

2. Add your theme to the list of themes in `config/tess.yml` (see `config/tess.example.yml` for reference). 
   The `primary` and `secondary` properties are colours that will be used in the various SVG icons in TeSS.  
```yml
default: &default
  # ...  
  themes:
    default:
      primary: '#047eaa' # Blue by default
      secondary: '#f47d21' # Orange by default
    # ...
    my_theme:
      primary: '#ff0000'
      secondary: '#ffff00' 
```

3. Enable your theme as the default them according to the section above.

4. Create a symlink for the theme's SVG images:

```shell
    ln -s app/assets/images/modern app/assets/images/themes/my_theme
```

*Alternatively, if you would like to make changes to the SVG images (beyond the colour changes that are automatically applied),
you may want to copy the images instead of making a symlink.*

In your theme's .scss file you can tweak any of the existing variables, add overrides for any Bootstrap variables ([reference](https://github.com/twbs/bootstrap-sass/blob/master/assets/stylesheets/bootstrap/_variables.scss)) 
and add new CSS/Sass styles (look at the other themes in that directory, and the `mixins/_modern_base.scss` mixin for reference).

Be sure to recompile assets (`bundle exec rake assets:recompile`), or rebuild your docker image, 
and restart the application to apply the new styles (except in development mode, where CSS changes should be applied automatically).

You can visit <http://localhost:3000/theme_showcase> on your local instance to see various UI elements with the
current theme applied. 

You can also add a query parameter `theme_preview` to the URL of any page to preview different themes, e.g. <http://localhost:3000/theme_showcase?theme_preview=blue>

## Text changes

Much of the static text content of TeSS is sourced from YML files stored in `config/locales`, e.g. `en.yml`. 

If you wish to alter any of this text, instead of modifying the files directly, create a new YML file under 
`config/locales/overrides` with the same locale suffix (e.g. `config/locales/overrides/my_app.en.yml`).

In that file, you add any strings you want to override, for example:
```yml
  en:
    home:
      welcome: Welcome to my new training portal!
```

Files in the `overrides` directory will be automatically loaded, except when in the Rails `test` environment. 

Read more about Rails' internationalization here: https://guides.rubyonrails.org/i18n.html
