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
    [200, { 'content-type' => 'application/json' }, [{ response: { docs: docs } }.to_json]]
  end
end
