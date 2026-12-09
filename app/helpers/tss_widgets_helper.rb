# Helpers for the optional TS4NFDI Terminology Service Suite widgets integration.
module TssWidgetsHelper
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

  def tss_autocomplete_parameters(field)
    return unless tss_widgets_enabled?

    return 'obsoletes=false' if field.to_s == 'keywords'

    roots = TeSS::Config.tss_widgets.dig(field.to_s, 'allChildrenOf')
    iris = Array(roots).compact_blank.flat_map { |value| value.split(',') }.map(&:strip).compact_blank.uniq
    "type=class&obsoletes=false&allChildrenOf=#{iris.join(',')}" if iris.any?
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
               runtime_url: asset_path('tss_widgets_runtime.js'),
               css_url: asset_path('terminology-service-suite-js.css'),
               dialog_label: t('tss_widgets.dialog_label'),
               loading_label: t('tss_widgets.loading'),
               error_label: t('tss_widgets.unavailable'),
               open_label: t('tss_widgets.open_term'),
               close_label: t('tss_widgets.close')
             })
  end
end
