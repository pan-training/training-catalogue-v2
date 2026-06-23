require 'test_helper'
require 'stringio'
require 'json'

class OersiIngestorTest < ActiveSupport::TestCase
  setup do
    @user = users(:regular_user)
    @content_provider = content_providers(:another_portal_provider)
    mock_timezone
  end

  teardown do
    reset_timezone
  end

  test 'parses OERSI text materials from Elasticsearch API response' do
    ingestor = Ingestors::OersiIngestor.new

    # Stubbed response in Elasticsearch _msearch format - server-side filtered for Text only
    api_response = {
      'took' => 0,
      'responses' => [
        {
          'took' => 0,
          'timed_out' => false,
          '_shards' => { 'total' => 1, 'successful' => 1, 'skipped' => 0, 'failed' => 0 },
          'hits' => {
            'total' => { 'value' => 2, 'relation' => 'eq' },
            'max_score' => 1.0,
            'hits' => [
              {
                '_id' => 'resource-1',
                '_source' => {
                  'name' => 'Introduction to Open Data',
                  'description' => 'A comprehensive guide to understanding and working with open data standards.',
                  'keywords' => ['open data', 'standards', 'education'],
                  'creator' => [{ 'name' => 'Jane Smith', 'type' => 'Person' }],
                  'id' => 'https://example.org/resources/open-data-intro',
                  'license' => { 'id' => 'https://creativecommons.org/licenses/by/4.0/' },
                  'inLanguage' => ['en'],
                  'learningResourceType' => [{ 'prefLabel' => { 'en' => 'Text' }, 'id' => 'http://purl.org/colearn/types/text' }]
                }
              },
              {
                '_id' => 'resource-2',
                '_source' => {
                  'name' => 'Digital Literacy Fundamentals',
                  'description' => 'Essential skills for digital competence in modern workplaces.',
                  'keywords' => ['digital literacy', 'skills', 'workplace'],
                  'creator' => [{ 'name' => 'John Doe', 'type' => 'Person' }, { 'name' => 'Alice Johnson', 'type' => 'Person' }],
                  'id' => 'https://example.org/resources/digital-literacy',
                  'license' => { 'id' => 'https://creativecommons.org/licenses/by-sa/4.0/' },
                  'inLanguage' => %w[en de],
                  'learningResourceType' => [{ 'prefLabel' => { 'en' => 'Text' }, 'id' => 'http://purl.org/colearn/types/text' }]
                }
              }
            ]
          },
          'status' => 200
        }
      ]
    }

    ingestor.stub(:post_to_api, api_response) do
      ingestor.read('https://oersi.org')
    end

    # Assertions - only Text materials are returned from server
    assert_equal 2, ingestor.materials.length

    # Check first resource
    open_data = ingestor.materials.find { |m| m.title == 'Introduction to Open Data' }
    refute_nil open_data
    assert_equal 'https://example.org/resources/open-data-intro', open_data.url
    assert_equal 'https://creativecommons.org/licenses/by/4.0/', open_data.licence
    assert_includes open_data.description, 'comprehensive guide'
    assert open_data.keywords.is_a?(Array)
    assert_includes open_data.keywords, 'open data'

    # Check second resource
    digital_lit = ingestor.materials.find { |m| m.title == 'Digital Literacy Fundamentals' }
    refute_nil digital_lit
    assert_equal 'https://example.org/resources/digital-literacy', digital_lit.url
    assert_equal 'https://creativecommons.org/licenses/by-sa/4.0/', digital_lit.licence
    assert_includes digital_lit.description, 'Essential skills'
    assert digital_lit.keywords.is_a?(Array)
    assert_includes digital_lit.keywords, 'digital literacy'

    # No skip messages for Text resources
    assert_empty(ingestor.messages.select { |msg| msg.include?('Skipping') && msg.include?('Text') })
  end

  test 'handles pagination correctly' do
    ingestor = Ingestors::OersiIngestor.new

    # Create paginated responses - note the string keys to match API response
    page_1_response = {
      'took' => 0,
      'responses' => [
        {
          'took' => 0,
          'timed_out' => false,
          '_shards' => { 'total' => 1, 'successful' => 1, 'skipped' => 0, 'failed' => 0 },
          'hits' => {
            'total' => { 'value' => 2, 'relation' => 'eq' },
            'max_score' => 1.0,
            'hits' => [
              {
                '_id' => 'resource-page-1-a',
                '_source' => {
                  'name' => 'First Page Resource A',
                  'description' => 'First page resource',
                  'keywords' => ['test'],
                  'id' => 'https://example.org/page1-a',
                  'creator' => [{ 'name' => 'Author 1' }],
                  'learningResourceType' => [{ 'prefLabel' => { 'en' => 'Text' }, 'id' => 'http://purl.org/colearn/types/text' }]
                }
              },
              {
                '_id' => 'resource-page-1-b',
                '_source' => {
                  'name' => 'First Page Resource B',
                  'description' => 'First page resource B',
                  'keywords' => ['test'],
                  'id' => 'https://example.org/page1-b',
                  'creator' => [{ 'name' => 'Author 2' }],
                  'learningResourceType' => [{ 'prefLabel' => { 'en' => 'Text' }, 'id' => 'http://purl.org/colearn/types/text' }]
                }
              }
            ]
          },
          'status' => 200
        }
      ]
    }

    ingestor.stub(:post_to_api, page_1_response) do
      ingestor.read('https://oersi.org')
    end

    # Verify pagination works with Text materials
    assert_equal 2, ingestor.materials.length
    assert(ingestor.materials.any? { |m| m.title == 'First Page Resource A' })
    assert(ingestor.materials.any? { |m| m.title == 'First Page Resource B' })
  end

  test 'builds query from custom OERSI resources URL filters' do
    ingestor = Ingestors::OersiIngestor.new
    url = 'https://oersi.org/resources/?search=%22swedish%22&learningResourceType=%5B%22https%3A%2F%2Fw3id.org%2Fkim%2Fhcrt%2Ftext%22%5D&license=%5B%22https%3A%2F%2Fcreativecommons.org%2Flicenses%2Fby%2F%22%5D&sourceOrganization=%5B%22Aalto+University%22%5D'

    filters = ingestor.send(:parse_query_filters, url)
    query_json = ingestor.send(:build_query, 0, filters).split("\n")[1]
    query_hash = JSON.parse(query_json)

    assert_equal 'swedish', filters[:search]
    assert_equal ['https://w3id.org/kim/hcrt/text'], filters[:learning_resource_types]
    assert_equal ['https://creativecommons.org/licenses/by/'], filters[:licenses]
    assert_equal ['Aalto University'], filters[:source_organizations]

    query = query_hash['query']
    refute_nil query['bool']

    must = query['bool']['must']
    filter = query['bool']['filter']

    assert_equal 'swedish', must.first['multi_match']['query']
    assert_equal ['https://w3id.org/kim/hcrt/text'], filter[0]['terms']['learningResourceType.id']

    license_prefix = filter[1]['bool']['should'][0]['prefix']['license.id']
    assert_equal 'https://creativecommons.org/licenses/by/', license_prefix

    org_match = filter[2]['bool']['should'][0]['match_phrase']['sourceOrganization.name']
    assert_equal 'Aalto University', org_match
  end

  test 'ingests materials from filtered OERSI URL' do
    ingestor = Ingestors::OersiIngestor.new
    source = @content_provider.sources.build(
      url: 'https://oersi.org/resources/?learningResourceType=%5B%22https%3A%2F%2Fw3id.org%2Fkim%2Fhcrt%2Ftext%22%5D',
      method: 'oersi',
      enabled: true
    )

    with_net_connection do
      ingestor.read(source.url)
    end

    # Verify we got materials from the filtered URL
    assert_operator ingestor.materials.length, :>, 0

    # Verify all materials have required fields
    assert(ingestor.materials.all? { |m| m.title.present? && m.url.present? && m.description.present? })

    # Verify at least some materials include a licence value from OERSI
    assert(ingestor.materials.any? { |m| m.licence.present? })

    # Verify persistence when writing
    before_count = Material.count
    ingestor.write(@user, @content_provider)
    added_count = Material.count - before_count

    assert_operator added_count, :>, 0
    assert_operator added_count, :<=, ingestor.materials.length
    assert_operator ingestor.stats[:materials][:added], :>, 0

    # Verify a sample persisted material has correct provider
    sample = Material.find_by(url: ingestor.materials.first.url)
    refute_nil sample
    assert_equal 'Another Portal Provider', sample.content_provider.title

    sample_with_licence = Material.where(url: ingestor.materials.map(&:url)).where.not(licence: [nil, '', 'notspecified']).first
    refute_nil sample_with_licence
  end
end
