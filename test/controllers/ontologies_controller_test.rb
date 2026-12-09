require 'test_helper'

class OntologiesControllerTest < ActionController::TestCase
  include Devise::Test::ControllerHelpers

  test 'should filter topics' do
    get :topics, params: { filter: 'metab', format: :json }
    assert_response :success

    res = JSON.parse(response.body)
    assert_equal 3, res.length
    assert_includes res.map { |t| t['preferred_label'] }, 'Metabolomics'
  end

  test 'should filter operations' do
    get :operations, params: { filter: 'metab', format: :json }
    assert_response :success

    res = JSON.parse(response.body)
    assert_equal 3, res.length
    assert_includes res.map { |t| t['preferred_label'] }, 'Metabolic network modelling'
  end

  test 'should filter all terms' do
    get :terms, params: { filter: 'rna', format: :json }
    assert_response :success

    res = JSON.parse(response.body)
    assert_equal 17, res.length
    labels = res.map { |t| t['preferred_label'] }
    uris = res.map { |t| t['uri'] }
    assert_includes labels, 'RNA splicing'
    assert_includes uris, 'http://edamontology.org/topic_3523'
    assert_includes uris, 'http://edamontology.org/operation_3563'
  end

  test 'should include panet topics' do
    get :topics, params: { filter: 'small angle', format: :json }
    assert_response :success

    res = JSON.parse(response.body)
    assert_includes res.map { |t| t['preferred_label'] }, 'small angle scattering'
    assert_includes res.map { |t| t['uri'] }, 'http://purl.org/pan-science/PaNET/PaNET01124'
  end

  test 'find the destination and local label of selected ontology terms' do
    {
      'http://edamontology.org/topic_3523' => ['topic', 'RNAi experiment'],
      'http://edamontology.org/operation_3563' => ['operation', 'RNA-seq read count analysis'],
      'http://purl.org/pan-science/PaNET/PaNET01124' => ['topic', 'small angle scattering']
    }.each do |uri, (kind, label)|
      get :tag_destination, params: { uri: uri, format: :json }
      assert_response :success
      result = JSON.parse(response.body)
      assert_equal kind, result['kind']
      assert_equal label, result['preferred_label']
    end
  end

  test 'allow a term not known to the local ontology registry as a keyword' do
    get :tag_destination, params: { uri: 'https://example.org/terms/unrecognized', format: :json }
    assert_response :success
    assert_equal({ 'kind' => 'keyword' }, JSON.parse(response.body))
  end

  test 'should filter multiple times' do
    get :terms, params: { filter: 'data', format: :json }
    assert_response :success
    res = JSON.parse(response.body)
    assert_equal 27, res.length
    assert_includes res.map { |t| t['preferred_label'] }, 'Database management'

    get :terms, params: { filter: 'xylophone', format: :json }
    assert_response :success
    res = JSON.parse(response.body)
    assert_equal 0, res.length

    get :terms, params: { filter: 'data', format: :json }
    assert_response :success
    res = JSON.parse(response.body)
    assert_equal 27, res.length
    assert_includes res.map { |t| t['preferred_label'] }, 'Database management'
  end

  test 'should filter out deprecated terms' do
    # <Edam::Term @ontology=Edam::OldOntology, @uri=http://edamontology.org/operation_0467, label: Protein secondary structure prediction (integrated)>
    # <Edam::Term @ontology=Edam::OldOntology, @uri=http://edamontology.org/operation_0421, label: Protein folding site prediction>
    # <Edam::Term @ontology=Edam::OldOntology, @uri=http://edamontology.org/operation_3088, label: Protein property calculation (from sequence)>
    # <Edam::Term @ontology=Edam::OldOntology, @uri=http://edamontology.org/operation_2506, label: Protein sequence alignment analysis>
    deprecated_protein_operation_uris = %w(
    http://edamontology.org/operation_0467
    http://edamontology.org/operation_0421
    http://edamontology.org/operation_3088
    http://edamontology.org/operation_2506)

    deprecated_protein_operation_uris.each do |uri|
      term = Edam::Ontology.instance.lookup(uri)
      assert term, "#{uri} should be present in Edam ontology"
      assert term.deprecated?, "#{uri} should be flagged as deprecated in Edam ontology"
    end

    get :operations, params: { filter: 'Protein ', format: :json }
    assert_response :success
    res = JSON.parse(response.body)
    uris = res.map { |t| t['uri'] }
    refute (uris & deprecated_protein_operation_uris).any?, "Response should not contain any deprecated URIs"
  end
end
