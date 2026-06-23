require 'nokogiri'
require 'json'
require 'rest-client'
require 'uri'

module Ingestors
  class OersiIngestor < Ingestor
    BASE_URL = 'https://oersi.org'.freeze
    API_ENDPOINT = "#{BASE_URL}/api/search//_msearch".freeze
    INDEX_NAME = 'oer_data_internal'.freeze
    PAGE_SIZE = 50
    SEARCH_FIELDS = %w[name creator.name description keywords].freeze

    def self.config
      {
        key: 'oersi',
        title: 'OERSI (Open Educational Resources Search Index)',
        category: :materials,
        user_agent: 'TeSS Bot'
      }
    end

    def read(url = nil)
      page_url = url.presence || BASE_URL
      query_filters = parse_query_filters(page_url)

      begin
        process_all_pages(query_filters)
      rescue Exception => e
        @messages << "#{self.class.name} failed with: #{e.message}"
      end

      nil
    end

    private

    def process_all_pages(query_filters)
      from = 0
      total_hits = nil
      resources_fetched = 0

      loop do
        results = fetch_page(from, query_filters)
        break unless results

        hits = results['hits']['hits']
        break if hits.empty?

        total_hits ||= results['hits']['total']['value']

        hits.each do |hit|
          material = build_material(hit['_source'])
          add_material(material) if material
        rescue StandardError => e
          @messages << "Failed to parse OERSI resource: #{e.message}"
        end

        resources_fetched += hits.length
        from += PAGE_SIZE

        # Safety check to avoid infinite loops
        break if resources_fetched >= total_hits
      end
    end

    def fetch_page(from, query_filters)
      query_body = build_query(from, query_filters)

      begin
        response = post_to_api(query_body)

        # Handle Elasticsearch multi-search response format
        raise 'Invalid API response format' unless response['responses'] && response['responses'].first

        response['responses'].first
      rescue StandardError => e
        @messages << "Failed to fetch OERSI page (from: #{from}): #{e.message}"
        nil
      end
    end

    def build_query(from, query_filters)
      # NDJSON format for Elasticsearch _msearch
      index_line = { index: INDEX_NAME }.to_json
      query_line = {
        query: build_elasticsearch_query(query_filters),
        size: PAGE_SIZE,
        from:,
        track_total_hits: true
      }.to_json

      "#{index_line}\n#{query_line}\n"
    end

    def parse_query_filters(url)
      uri = URI.parse(url)
      params = Rack::Utils.parse_nested_query(uri.query)

      {
        search: normalize_search_value(params['search']),
        learning_resource_types: parse_array_param(params['learningResourceType']),
        licenses: parse_array_param(params['license']),
        source_organizations: parse_array_param(params['sourceOrganization'])
      }
    rescue URI::InvalidURIError
      {}
    end

    def normalize_search_value(value)
      return nil if value.blank?

      value.to_s.strip.gsub(/\A"|"\z/, '')
    end

    def parse_array_param(value)
      return [] if value.blank?

      raw = value.is_a?(Array) ? value.first : value
      return [] if raw.blank?

      parsed = JSON.parse(raw)
      parsed.is_a?(Array) ? parsed.map(&:to_s).map(&:strip).reject(&:blank?) : [parsed.to_s.strip]
    rescue JSON::ParserError
      [raw.to_s.strip].reject(&:blank?)
    end

    def build_elasticsearch_query(query_filters)
      must_clauses = []
      filter_clauses = []

      search = query_filters[:search]
      if search.present?
        must_clauses << {
          multi_match: {
            query: search,
            fields: SEARCH_FIELDS,
            type: 'best_fields'
          }
        }
      end

      learning_resource_types = query_filters[:learning_resource_types] || []
      filter_clauses << { terms: { 'learningResourceType.id' => learning_resource_types } } if learning_resource_types.any?

      licenses = query_filters[:licenses] || []
      if licenses.any?
        filter_clauses << {
          bool: {
            should: licenses.map { |license| { prefix: { 'license.id' => license } } },
            minimum_should_match: 1
          }
        }
      end

      source_organizations = query_filters[:source_organizations] || []
      if source_organizations.any?
        filter_clauses << {
          bool: {
            should: source_organizations.map { |org| { match_phrase: { 'sourceOrganization.name' => org } } },
            minimum_should_match: 1
          }
        }
      end

      return { match_all: {} } if must_clauses.empty? && filter_clauses.empty?

      query = { bool: {} }
      query[:bool][:must] = must_clauses if must_clauses.any?
      query[:bool][:filter] = filter_clauses if filter_clauses.any?
      query
    end

    def post_to_api(body)
      response = RestClient.post(
        API_ENDPOINT,
        body,
        headers: {
          'Content-Type' => 'application/x-ndjson',
          'User-Agent' => config[:user_agent]
        }
      )

      # Handle both RestClient::Response and plain Hash (for testing)
      if response.is_a?(Hash)
        response
      else
        JSON.parse(response.body)
      end
    rescue RestClient::ExceptionWithResponse => e
      raise "API error (#{e.http_code}): #{e.response.body}"
    end

    def build_material(source)
      title = source['name']&.to_s&.strip
      url = source['id']&.to_s&.strip
      description = extract_description(source)
      licence = extract_licence(source)

      if title.blank? || url.blank? || description.blank?
        @messages << 'Skipping OERSI resource due to missing required fields (title/url/description)'
        return nil
      end

      keywords = extract_keywords(source)

      OpenStruct.new(
        title: ensure_utf8(title),
        url: ensure_utf8(url),
        description: ensure_utf8(description),
        keywords:,
        licence:
      )
    end

    def ensure_utf8(str)
      return nil if str.nil?

      str.to_s.force_encoding('UTF-8').scrub('?')
    end

    def extract_description(source)
      # Prefer description, fall back to description_generated or keywords
      desc = source['description']&.to_s&.strip
      return ensure_utf8(desc) if desc.present?

      desc = source['description_generated']&.to_s&.strip
      return ensure_utf8(desc) if desc.present?

      keywords = source['keywords']
      keywords_str = keywords.join('; ') if keywords.is_a?(Array) && keywords.any?
      ensure_utf8(keywords_str)
    end

    def extract_keywords(source)
      keywords = source['keywords']
      return [] unless keywords.is_a?(Array) && keywords.any?

      # Clean and encode keywords to UTF-8, return as array
      keywords.map do |keyword|
        str = keyword.to_s.strip
        ensure_utf8(str)
      end.reject(&:blank?)
    end

    def extract_licence(source)
      licence = source.dig('license', 'id')
      normalized = ensure_utf8(licence)
      normalized.present? ? normalized : 'notspecified'
    end
  end
end
