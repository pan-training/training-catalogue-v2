# Helpers for the optional TS4NFDI Terminology Service Suite widgets integration.
module TssWidgetsHelper
  # Metadata widget tab ids, mapped to their enable/disable option.
  TSS_WIDGET_TABS = {
    'synonyms' => 'altNamesTab',
    'hierarchy' => 'hierarchyTab',
    'crossref' => 'crossRefTab',
    'ontology' => 'terminologyInfoTab',
    'graphview' => 'graphViewTab',
    'depiction' => 'termDepictionTab',
    'entityinfo' => 'entityInfoTab',
    'entityrelations' => 'entityRelationTab'
  }.freeze

  TSS_WIDGET_DEFAULT_TABS = %w[synonyms].freeze

  def tss_widgets_enabled?
    config = TeSS::Config.tss_widgets
    config.present? && config['enabled'] && config['api'].present?
  end

  def tss_entity_info_data(term)
    return {} unless tss_widgets_enabled?

    { tss_entity_info: 'true', tss_iri: term.uri, tss_ontology_id: tss_ontology_id_for(term) }
  end

  def tss_ontology_id_for(term)
    config = TeSS::Config.tss_widgets
    ontology_ids = config['ontology_ids'] || {}
    match = ontology_ids.find { |prefix, _| term.uri.to_s.start_with?(prefix.to_s) }

    match&.last.presence || config['ontology_id'].presence || 'edam'
  end

  # Enabled metadata widget tabs. Tabs that are not listed are hidden.
  def tss_widget_tabs
    config = TeSS::Config.tss_widgets || {}
    return TSS_WIDGET_DEFAULT_TABS unless config.key?('tabs')

    Array(config['tabs'])
      .flat_map { |tab| tab.to_s.split(',') }
      .map(&:strip)
      .select { |tab| TSS_WIDGET_TABS.key?(tab) }
      .uniq
  end

  # Translated tab names, passed to the widget. Placeholders such as `{ontology_id}`, `{ontology_code}`,
  # `{iri}` and `{entity_type}` are filled in per term when the hover card is rendered.
  def tss_widget_tab_names
    tss_widget_tabs.index_with { |tab| t("tss_widgets.tabs.#{tab}") }
  end

  # Restricts terminology lookups to the configured TSS collection, e.g.
  # `collectionId=https://w3id.org/ts4nfdi/collection/...`
  def tss_collection_parameter
    collection_id = TeSS::Config.tss_widgets&.dig('collection_id').presence
    "collectionId=#{collection_id}" if collection_id
  end

  def tss_autocomplete_parameters(field)
    return unless tss_widgets_enabled?

    parameters = if field.to_s == 'keywords'
                   ['obsoletes=false']
                 else
                   roots = TeSS::Config.tss_widgets.dig(field.to_s, 'allChildrenOf')
                   iris = Array(roots).compact_blank.flat_map { |value| value.split(',') }.map(&:strip).compact_blank.uniq
                   return if iris.none?

                   ['type=class', 'obsoletes=false', "allChildrenOf=#{iris.join(',')}"]
                 end

    parameters << tss_collection_parameter
    parameters.compact.join('&')
  end

  def tss_widgets_config_tag
    return unless tss_widgets_enabled?

    config = TeSS::Config.tss_widgets
    tag.meta(name: 'tss-widgets-config',
             data: {
               api: config['api'],
               ontology_id: config['ontology_id'].presence || 'edam',
               entity_type: config['entity_type'].presence || 'term',
               use_legacy: config.fetch('use_legacy', true),
               ontology_url: config['ontology_url'].presence,
               parameter: tss_collection_parameter,
               runtime_url: asset_path('tss_widgets_runtime.js'),
               css_url: asset_path('terminology-service-suite-js.css'),
               tabs: tss_widget_tabs.join(','),
               tab_names: tss_widget_tab_names.to_json,
               dialog_label: t('tss_widgets.dialog_label'),
               loading_label: t('tss_widgets.loading'),
               error_label: t('tss_widgets.unavailable'),
               open_label: t('tss_widgets.open_term'),
               close_label: t('tss_widgets.close')
             })
  end
end
