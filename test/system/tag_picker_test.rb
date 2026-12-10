require 'application_system_test_case'

class TagPickerTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  PANET_ROOT = 'http://purl.org/pan-science/PaNET/PaNET00001'.freeze
  TOPICS_ROOT = 'http://edamontology.org/topic_0003'.freeze
  OPERATIONS_ROOT = 'http://edamontology.org/operation_0004'.freeze

  setup do
    @app = Capybara.app
    app = @app
    Capybara.app = lambda do |env|
      path = env['PATH_INFO']
      if path == '/tss-test/select'
        ols_response(env)
      elsif path.match?(%r{\A/tss-test/ontologies/[^/]+/terms/.+/jstree\z})
        ols_jstree_response
      elsif path.match?(%r{\A/tss-test/(?:ontologies/[^/]+/)?terms\z})
        ols_term_response(env)
      elsif @fail_tss_runtime && path.match?(%r{/tss_widgets_runtime(?:-[0-9a-f]+)?\.js\z})
        [404, { 'content-type' => 'text/plain' }, ['Not found']]
      else
        app.call(env)
      end
    end
    @settings = {
      'enabled' => true,
      'api' => '/tss-test/',
      'ontology_id' => 'edam',
      'ontology_ids' => { 'http://purl.org/pan-science/PaNET/' => 'panet' },
      'scientific_topics' => { 'allChildrenOf' => [PANET_ROOT, TOPICS_ROOT] },
      'operations' => { 'allChildrenOf' => OPERATIONS_ROOT }
    }
  end

  teardown do
    Capybara.app = @app
  end

  test 'Keywords searches broadly and routes recognized ontology terms' do
    material = materials(:good_material)
    sign_in material.user

    with_settings({ tss_widgets: @settings }, true) do
      visit edit_material_path(material)
      dismiss_cookie_banner

      within('.tss-tag-fields') do
        assert_field 'Keywords'
        assert_field 'Scientific topics'
        assert_field 'Operations'
        assert_selector 'input[role="combobox"]', count: 3
        assert_no_selector '[data-role="multi-input-add"]'
        assert_no_selector '[data-role="autocompleter-input"]'
      end
      within('#multi_input_keywords') do
        assert_text 'good'
        find('.multiple-input-delete').click
        assert_no_text 'good'
      end

      choose_term('Keywords', 'small angle', /small angle scattering/)
      assert_text 'Added to Scientific Topics.'
      choose_term('Keywords', 'metabolic network', /Metabolic network modelling/)
      assert_text 'Added to Operations.'
      choose_term('Keywords', 'small angle', /small angle scattering/)
      assert_text 'Already added.'

      choose_term('Keywords', 'unrelated concept', /Unrelated concept/)
      assert_text 'Added to Keywords.'
      fill_in 'Keywords', with: 'Practical example'
      find_field('Keywords').send_keys(:enter)
      assert_text 'Added to Keywords.'
      assert_field 'Keywords', with: ''

      within('[data-prefix="material[scientific_topic_uris]"]') do
        assert_selector '[data-id="http://purl.org/pan-science/PaNET/PaNET01124"]', count: 1
      end
      within('[data-prefix="material[operation_uris]"]') do
        assert_text 'Metabolic network modelling'
        find('.delete-list-item').click
        assert_no_text 'Metabolic network modelling'
      end
      click_button 'Update Material'
      assert_current_path material_path(material)
    end

    material.reload
    assert_includes material.keywords, 'Practical example'
    assert_includes material.keywords, 'Unrelated concept'
    refute_includes material.keywords, 'good'
    assert_includes material.scientific_topics.map(&:uri), 'http://purl.org/pan-science/PaNET/PaNET01124'
    refute_includes material.operations.map(&:preferred_label), 'Metabolic network modelling'
  end

  test 'dedicated pickers use their own subtree filters and save terms' do
    material = materials(:good_material)
    sign_in material.user

    with_settings({ tss_widgets: @settings }, true) do
      visit edit_material_path(material)
      dismiss_cookie_banner

      choose_term('Scientific topics', 'small angle', /small angle scattering/)
      assert_text 'Added to Scientific Topics.'
      choose_term('Scientific topics', 'metabolomics', /Metabolomics/)
      assert_selector '[data-id="http://edamontology.org/topic_3172"]'
      choose_term('Operations', 'metabolic network', /Metabolic network modelling/)
      assert_text 'Added to Operations.'

      click_button 'Update Material'
      assert_current_path material_path(material)
    end

    material.reload
    assert_includes material.scientific_topics.map(&:uri), 'http://purl.org/pan-science/PaNET/PaNET01124'
    assert_includes material.scientific_topics.map(&:uri), 'http://edamontology.org/topic_3172'
    assert_includes material.operations.map(&:uri), 'http://edamontology.org/operation_3660'
    assert_equal ['good'], material.keywords
  end

  test 'pickers restrict terminology requests to the configured collection' do
    @collection_id = 'https://w3id.org/ts4nfdi/collection/ea173467-aeda-47d2-bda2-aace2feae246'
    material = materials(:good_material)
    sign_in material.user

    with_settings({ tss_widgets: @settings.merge('collection_id' => @collection_id) }, true) do
      visit edit_material_path(material)
      dismiss_cookie_banner

      choose_term('Keywords', 'small angle', /small angle scattering/)
      assert_text 'Added to Scientific Topics.'
    end
  end

  test 'hover cards restrict terminology requests to the configured collection' do
    @collection_id = 'https://w3id.org/ts4nfdi/collection/ea173467-aeda-47d2-bda2-aace2feae246'

    with_settings({ tss_widgets: @settings.merge('collection_id' => @collection_id) }, true) do
      visit material_path(materials(:material_with_optionals))
      trigger = first('[data-tss-entity-info]')
      page.execute_script("arguments[0].dispatchEvent(new MouseEvent('mouseover', { bubbles: true }));", trigger)
      assert_selector '#tss-entity-info-popover', text: 'Metabolomics'
    end
  end

  test 'TSS operations without a destination are added as keywords' do
    learning_path = learning_paths(:one)
    sign_in learning_path.user

    with_settings({ tss_widgets: @settings }, true) do
      visit edit_learning_path_path(learning_path)
      dismiss_cookie_banner

      assert_no_field 'Operations'
      fill_in 'Keywords', with: 'metabolic network'
      assert_selector '[role="option"]', text: /Metabolic network modelling/
      find_field('Keywords').send_keys(:arrow_down, :enter)
      assert_text 'Added to Keywords.'
      within('#multi_input_keywords') { assert_text 'Metabolic network modelling' }
    end
  end

  test 'forms keep their separate fields when TSS is disabled' do
    material = materials(:good_material)
    sign_in material.user

    with_settings({ tss_widgets: @settings.merge('enabled' => false) }, true) do
      visit edit_material_path(material)
      assert_no_selector '[data-role="tag-picker"]', visible: :all
      assert_separate_tag_fields
    end
  end

  test 'forms keep their separate fields when the TSS widget cannot load' do
    @fail_tss_runtime = true
    material = materials(:good_material)
    sign_in material.user

    with_settings({ tss_widgets: @settings }, true) do
      visit edit_material_path(material)
      assert_text 'Could not load the terminology widget.'
      assert_no_selector '.tss-tag-fields input[role="combobox"]'
      assert_separate_tag_fields
    end
  end

  test 'TSS widgets use the default EUI styling and keep the hover card open' do
    material = materials(:good_material)
    sign_in material.user

    with_settings({ tss_widgets: @settings }, true) do
      visit edit_material_path(material)
      fill_in 'Keywords', with: 'metabolic network'
      assert_selector '[role="option"]', text: /Metabolic network modelling/

      autocomplete_styles = page.evaluate_script(<<~JS)
        (function () {
          var option = document.querySelector('[role="option"]');
          var input = document.querySelector('.ts4nfdi-autocomplete-style input[role="combobox"]');
          return {
            rootFontSize: getComputedStyle(document.documentElement).fontSize,
            optionFontSize: Math.round(parseFloat(getComputedStyle(option).fontSize)),
            inputFontSize: Math.round(parseFloat(getComputedStyle(input).fontSize))
          };
        })();
      JS
      assert_equal '14px', autocomplete_styles['rootFontSize']
      assert_equal 14, autocomplete_styles['optionFontSize']
      assert_equal 14, autocomplete_styles['inputFontSize']
    end

    with_settings({ tss_widgets: @settings.merge('tabs' => %w[synonyms hierarchy]) }, true) do
      visit material_path(materials(:material_with_optionals))
      trigger = first('[data-tss-entity-info]')
      page.execute_script("arguments[0].dispatchEvent(new MouseEvent('mouseover', { bubbles: true }));", trigger)
      assert_selector '#tss-entity-info-popover [role="tab"]', text: 'Alternative names'

      metadata_styles = page.evaluate_script(<<~JS)
        (function () {
          var popover = document.querySelector('#tss-entity-info-popover');
          var tab = popover.querySelector('[role="tab"]');
          return {
            tabBackground: getComputedStyle(tab).backgroundColor,
            tabFontSize: Math.round(parseFloat(getComputedStyle(tab.querySelector('.euiTab__content')).fontSize)),
            textFontSize: Math.round(parseFloat(getComputedStyle(popover.querySelector('.ts4nfdi-metadata-style .euiText')).fontSize))
          };
        })();
      JS
      assert_equal 'rgba(0, 0, 0, 0)', metadata_styles['tabBackground']
      assert_equal 12, metadata_styles['tabFontSize']
      assert_equal 16, metadata_styles['textFontSize']

      page.execute_script(<<~JS)
        var tab = Array.from(document.querySelectorAll('#tss-entity-info-popover [role="tab"]')).find(function (t) {
          return t.textContent.trim() === 'Hierarchy';
        });
        tab.focus();
        tab.click();
      JS
      assert_selector '.ts4nfdi-metadata-style-tab-hierarchy button', wait: 15

      hierarchy_styles = page.evaluate_script(<<~JS)
        (function () {
          var popover = document.querySelector('#tss-entity-info-popover');
          var arrow = Array.from(popover.querySelectorAll('.ts4nfdi-metadata-style-tab-hierarchy button')).find(function (b) {
            return !b.textContent.trim() && b.querySelector('svg');
          });
          window.__tssArrow = arrow;
          return {
            arrowBackground: getComputedStyle(arrow).backgroundColor,
            popoverDisplay: getComputedStyle(popover).display
          };
        })();
      JS
      assert_equal 'rgba(0, 0, 0, 0)', hierarchy_styles['arrowBackground']
      assert_equal 'block', hierarchy_styles['popoverDisplay']

      page.execute_script(<<~JS)
        window.__tssArrow.focus();
        window.__tssArrow.click();
      JS
      sleep 0.5

      assert_selector '#tss-entity-info-popover', visible: true
      assert_equal 'block', page.evaluate_script("getComputedStyle(document.querySelector('#tss-entity-info-popover')).display")
    end
  end

  private

  def assert_separate_tag_fields
    assert_field 'material[keywords][]', with: 'good'
    assert_selector '[data-prefix="material[scientific_topic_uris]"] [data-role="autocompleter-input"]'
    assert_selector '[data-prefix="material[operation_uris]"] [data-role="autocompleter-input"]'
  end

  def dismiss_cookie_banner
    if has_link?('Allow necessary cookies', wait: 0)
      click_link 'Allow necessary cookies'
      assert_no_selector '#cookie-banner'
    end
  end

  def choose_term(field, query, label)
    fill_in field, with: query
    option = find('[role="option"]', text: label)
    assert_no_selector '[role="option"] .euiHealth'
    option.click
  end

  def ols_jstree_response
    nodes = [
      {
        id: 'topic_0003', parent: '#', iri: 'http://edamontology.org/topic_0003',
        text: 'Topic', state: { opened: true }, children: false,
        a_attr: { iri: 'http://edamontology.org/topic_0003', ontology_name: 'edam', title: 'Topic', class: 'is_a' },
        ontology_name: 'edam'
      },
      {
        id: 'topic_3172', parent: 'topic_0003', iri: 'http://edamontology.org/topic_3172',
        text: 'Metabolomics', state: { opened: false, selected: true }, children: true,
        a_attr: { iri: 'http://edamontology.org/topic_3172', ontology_name: 'edam', title: 'Metabolomics', class: 'is_a' },
        ontology_name: 'edam'
      }
    ]
    [200, { 'content-type' => 'application/json' }, [nodes.to_json]]
  end

  def ols_term_response(env)
    params = Rack::Request.new(env).params
    return [200, { 'content-type' => 'application/json' }, [{ _embedded: { terms: [] } }.to_json]] if
      @collection_id && params['collectionId'] != @collection_id

    iri = params['iri']
    term = {
      iri: iri,
      label: 'Metabolomics',
      short_form: 'topic_3172',
      obo_id: 'EDAM:3172',
      ontology_name: 'edam',
      ontology_prefix: 'EDAM',
      is_defining_ontology: true,
      is_obsolete: false,
      description: ['The systematic study of metabolites.'],
      synonyms: ['Metabolomics'],
      annotation: {}
    }
    [200, { 'content-type' => 'application/json' }, [{ _embedded: { terms: [term] } }.to_json]]
  end

  def ols_response(env)
    params = Rack::Request.new(env).params
    doc, scope = case params['q']
                 when 'small angle'
                   [{ iri: 'http://purl.org/pan-science/PaNET/PaNET01124', label: 'small angle scattering',
                      ontology_name: 'panet', short_form: 'PaNET01124', type: 'class' }, [PANET_ROOT, TOPICS_ROOT]]
                 when 'metabolomics'
                   [{ iri: 'http://edamontology.org/topic_3172', label: 'Metabolomics',
                      ontology_name: 'edam', short_form: 'topic_3172', type: 'class' }, [PANET_ROOT, TOPICS_ROOT]]
                 when 'metabolic network'
                   [{ iri: 'http://edamontology.org/operation_3660', label: 'Metabolic network modelling',
                      ontology_name: 'edam', short_form: 'operation_3660', type: 'class' }, [OPERATIONS_ROOT]]
                 when 'unrelated concept'
                   [{ iri: 'http://example.org/concept', label: 'Unrelated concept',
                      ontology_name: 'example', short_form: 'concept', type: 'class' }, []]
                 end
    roots = params['allChildrenOf'].to_s.split(',')
    docs = doc && (roots.empty? || (roots == scope && params['type'] == 'class')) && !params.key?('ontology') ? [doc] : []
    docs = [] if @collection_id && params['collectionId'] != @collection_id
    [200, { 'content-type' => 'application/json' }, [{ response: { docs: docs } }.to_json]]
  end
end
