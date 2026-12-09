require 'test_helper'

class TssWidgetsHelperTest < ActionView::TestCase
  setup do
    @term = OpenStruct.new(uri: 'http://edamontology.org/topic_0121', preferred_label: 'Proteomics')
    @config = {
      'enabled' => true,
      'api' => 'https://www.ebi.ac.uk/ols4/api/',
      'ontology_id' => 'edam',
      'entity_type' => 'term',
      'use_legacy' => true,
      'ontology_url' => 'https://www.ebi.ac.uk/ols4/ontologies/'
    }
  end

  test 'widgets are disabled by default' do
    TeSS::Config.stub(:tss_widgets, @config.merge('enabled' => false)) do
      assert_not tss_widgets_enabled?
      assert_equal({}, tss_entity_info_data(@term))
      assert_nil tss_widgets_config_tag
    end
  end

  test 'widgets are disabled when no API is configured' do
    TeSS::Config.stub(:tss_widgets, @config.merge('api' => nil)) do
      assert_not tss_widgets_enabled?
    end
  end

  test 'entity info data attributes are added when enabled' do
    TeSS::Config.stub(:tss_widgets, @config) do
      assert tss_widgets_enabled?

      data = tss_entity_info_data(@term)
      assert_equal 'true', data[:tss_entity_info]
      assert_equal 'http://edamontology.org/topic_0121', data[:tss_iri]

      html = link_to(@term.preferred_label, @term.uri, data: data)
      assert_includes html, 'data-tss-entity-info="true"'
      assert_includes html, 'data-tss-iri="http://edamontology.org/topic_0121"'
    end
  end

  test 'entity info data uses the ontology matching the term URI' do
    config = @config.merge('ontology_ids' => { 'http://purl.org/pan-science/PaNET/' => 'panet' })
    panet_term = OpenStruct.new(uri: 'http://purl.org/pan-science/PaNET/PaNET2020044',
                                preferred_label: 'emission momentum')

    TeSS::Config.stub(:tss_widgets, config) do
      assert_equal 'panet', tss_entity_info_data(panet_term)[:tss_ontology_id]
      assert_equal 'edam', tss_entity_info_data(@term)[:tss_ontology_id]
    end
  end

  test 'config tag exposes the widget configuration and asset URLs' do
    config = @config.merge('ontology_ids' => { 'http://purl.org/pan-science/PaNET/' => 'panet',
                                              'http://edamontology.org/' => 'edam' })
    TeSS::Config.stub(:tss_widgets, config) do
      html = tss_widgets_config_tag

      assert_includes html, 'name="tss-widgets-config"'
      assert_includes html, 'data-api="https://www.ebi.ac.uk/ols4/api/"'
      assert_includes html, 'data-ontology-id="edam"'
      assert_includes html, 'data-entity-type="term"'
      assert_includes html, 'data-use-legacy="true"'
      assert_includes html, 'data-ontology-url="https://www.ebi.ac.uk/ols4/ontologies/"'
      assert_includes html, 'data-runtime-url='
      assert_includes html, 'data-css-url='
      assert_includes html, 'data-dialog-label="Term details"'
      assert_includes html, 'data-open-label="Open term"'
      assert_includes html, 'data-close-label="Close term details"'
      refute_includes html, 'translation missing'
    end
  end

  test 'autocomplete filters are independent of the hover card ontology mapping' do
    config = @config.merge('scientific_topics' => { 'allChildrenOf' => ['http://example.org/panet', 'http://example.org/topics'] },
                           'operations' => { 'allChildrenOf' => 'http://example.org/operations, http://example.org/other' })
    TeSS::Config.stub(:tss_widgets, config) do
      assert_equal 'obsoletes=false', tss_autocomplete_parameters(:keywords)
      assert_equal 'type=class&obsoletes=false&allChildrenOf=http://example.org/panet,http://example.org/topics',
                   tss_autocomplete_parameters(:scientific_topics)
      assert_equal 'type=class&obsoletes=false&allChildrenOf=http://example.org/operations,http://example.org/other',
                   tss_autocomplete_parameters(:operations)
    end
    TeSS::Config.stub(:tss_widgets, @config) do
      assert_nil tss_autocomplete_parameters(:scientific_topics)
    end
  end

  private

  def asset_path(source, _options = {})
    "/assets/#{source}"
  end
end
