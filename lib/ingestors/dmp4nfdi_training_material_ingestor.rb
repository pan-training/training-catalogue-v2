require 'nokogiri'
require 'open-uri'

module Ingestors
  class Dmp4nfdiTrainingMaterialIngestor < Ingestor
    include Concerns::ZenodoMaterialMetadata

    ROOT_URL = 'https://dmp.services.base4nfdi.de'.freeze
    MATERIALS_PATH = '/docs/training-material/'.freeze

    def self.config
      {
        key: 'dmp4nfdi_training_material',
        title: 'DMP4NFDI Training Materials',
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
      doc.css('div[class*="-material-card-grid"]').each do |grid|
        section = section_name(grid)
        grid.css('h3').each do |heading|
          material = build_material(heading, section)
          add_material(enrich_from_zenodo(material)) if material
        rescue StandardError => e
          @messages << "Failed to parse DMP4NFDI training material: #{e.message}"
        end
      end
    end

    def section_name(grid)
      heading = grid.xpath('preceding::*[self::h2 or self::h3][1]').first
      heading&.text&.squish&.sub(/\s+Training Materials\s*&\s*Guides\z/i, '')
    end

    def build_material(heading, section)
      link = heading.at_css('a')
      title = link&.text&.squish
      url = link&.[]('href')&.strip
      badge = heading.xpath('following-sibling::div[contains(@class,"material-types-badges")][1]')
                     .first&.at_css('.material-type-badge')&.text&.squish
      description = heading.xpath('following-sibling::p[contains(@class,"material-description")][1]')
                           .first&.text&.squish

      if title.blank? || url.blank? || description.blank?
        @messages << 'Skipping DMP4NFDI training material due to missing required fields (title/url/description)'
        return nil
      end

      resource_type, other_types = resource_type_attributes(badge)

      OpenStruct.new(
        title:,
        url:,
        description:,
        doi: doi_from_url(url),
        keywords: [section, badge].compact_blank.uniq,
        resource_type:,
        other_types:
      )
    end

    def resource_type_attributes(value)
      raw = value.to_s.squish
      return [[], nil] if raw.blank?

      type = raw.downcase

      mapped =
        if type.include?('slide') || type.include?('presentation')
          'presentation'
        elsif type.include?('self-learning') || type.include?('module')
          'module'
        elsif type.include?('concept')
          'lesson-plan'
        elsif type.include?('oer') || type.include?('open educational')
          'other'
        elsif type.include?('guide')
          'guide'
        else
          'other'
        end

      [[mapped], mapped == 'other' ? raw.presence : nil]
    end
  end
end
