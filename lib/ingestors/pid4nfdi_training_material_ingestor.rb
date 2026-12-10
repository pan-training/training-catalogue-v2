require 'nokogiri'
require 'open-uri'

module Ingestors
  class Pid4nfdiTrainingMaterialIngestor < Ingestor
    include Concerns::ZenodoMaterialMetadata

    ROOT_URL = 'https://pid.services.base4nfdi.de'.freeze
    MATERIALS_PATH = '/resources/training-material/'.freeze

    DIFFICULTY_LEVELS = {
      'novice' => 0,
      'advanced beginner' => 0,
      'beginner' => 0,
      'competent' => 1,
      'intermediate' => 1,
      'proficient' => 2,
      'advanced' => 2,
      'expert' => 2
    }.freeze

    def self.config
      {
        key: 'pid4nfdi_training_material',
        title: 'PID4NFDI Training Materials',
        category: :materials,
        user_agent: 'TeSS Bot'
      }
    end

    def read(url)
      page_url = url.presence || "#{ROOT_URL}#{MATERIALS_PATH}"

      begin
        process_page(page_url)
      rescue Exception => e
        @messages << "#{self.class.name} failed with: #{e.message}"
      end

      nil
    end

    private

    def process_page(url)
      doc = Nokogiri::HTML5.parse(open_url(url, raise: true))
      doc.css('.pid-card').each do |node|
        material = build_material(node)
        add_material(enrich_from_zenodo(material)) if material
      rescue StandardError => e
        @messages << "Failed to parse PID4NFDI training material: #{e.message}"
      end
    end

    def build_material(node)
      link = node.at_css('h3 a')
      title = clean_title(link&.text)
      url = link&.[]('href')&.strip
      description = node.at_css('.pid-description')&.text&.squish

      if title.blank? || url.blank? || description.blank?
        @messages << 'Skipping PID4NFDI training material due to missing required fields (title/url/description)'
        return nil
      end

      metadata = extract_metadata(node)
      resource_type, other_types = resource_type_attributes(node['data-type'])

      material = OpenStruct.new(
        title:,
        url:,
        description:,
        doi: doi_from_url(url),
        keywords: keywords(node),
        resource_type:,
        other_types:,
        learning_objectives: metadata['Learning Outcomes'],
        target_audience: split_list(metadata['Target Group']),
        authors: split_people(metadata['Authors']),
        contributors: split_people(metadata['Contributors'])
      )
      difficulty_level = difficulty_level(metadata['Proficiency Level'])
      material.difficulty_level = difficulty_level if difficulty_level.present?
      licence = normalize_licence(metadata['License'])
      material.licence = licence if licence.present?
      material
    end

    def extract_metadata(node)
      node.css('.pid-metadata dt').each_with_object({}) do |dt, metadata|
        dd = dt.xpath('following-sibling::dd[1]').first
        metadata[dt.text.squish.sub(/:\z/, '')] = dd&.text&.squish
      end
    end

    def keywords(node)
      badges = node.css('.pid-type-badge').map { |badge| badge.text.squish }
      ([node['data-provider'], node['data-domain']] + badges)
        .compact_blank
        .map(&:squish)
        .uniq
        .first(20)
    end

    def clean_title(value)
      value.to_s.squish.sub(/\A[^\p{L}\p{N}]+/, '').strip
    end

    def normalize_licence(value)
      return nil if value.blank?

      dictionary = LicenceDictionary.instance
      normalized = dictionary.normalize_id(value.to_s.strip)
      return normalized if normalized

      value.to_s.scan(/[A-Za-z0-9][A-Za-z0-9.+-]*/).each do |token|
        normalized = dictionary.normalize_id(token)
        return normalized if normalized
      end

      nil
    end

    def difficulty_level(value)
      return nil if value.blank?

      levels = value.to_s.downcase.split(',').map(&:squish).filter_map { |level| DIFFICULTY_LEVELS[level] }
      return nil if levels.empty?

      %w[beginner intermediate advanced][levels.max]
    end

    def split_list(value)
      return [] if value.blank?

      value.to_s.split(/[;,]/).map(&:squish).reject(&:blank?)
    end

    def split_people(value)
      return [] if value.blank?

      text = value.to_s.squish.gsub(%r{\s*,?\s*https?://orcid\.org/\S+}i, '').gsub(/\s*&\s*/, ';')
      names = text.split(';').flat_map do |group|
        group = group.squish
        next [] if group.blank?

        if group.include?(',')
          parts = group.split(',').map(&:squish)
          parts.length == 2 && parts.first.split.length == 1 ? [group] : parts
        else
          [group]
        end
      end

      names.map { |name| name.squish.sub(/\A&\s*/, '').sub(/,\z/, '') }
           .reject(&:blank?)
           .map { |name| { name: } }
    end

    def resource_type_attributes(value)
      raw = value.to_s.squish
      return [[], nil] if raw.blank?

      type = raw.downcase

      mapped =
        if type.match?(/collection|registry|database|knowledge hub|community/)
          'other'
        elsif type.include?('video')
          'video'
        elsif type.include?('slide') || type.include?('presentation')
          'presentation'
        elsif type.include?('game')
          'game'
        elsif type.include?('course')
          'full-course'
        elsif type.include?('tutorial')
          'tutorial'
        elsif type.include?('module')
          'module'
        elsif type.include?('quiz') || type.include?('assessment')
          'assessment'
        elsif type.include?('hands-on') || type.include?('exercise')
          'activity'
        elsif type.include?('interactive')
          'interactive'
        elsif type.match?(/documentation|manual|guide|handbook|cookbook|white paper|strategic/)
          'guide'
        else
          'other'
        end

      [[mapped], mapped == 'other' ? raw.presence : nil]
    end
  end
end
