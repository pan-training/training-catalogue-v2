require 'nokogiri'
require 'open-uri'

module Ingestors
  class HmcRecommendedMaterialIngestor < Ingestor
    ROOT_URL = 'https://helmholtz-metadaten.de'.freeze
    MATERIALS_PATH = '/self-learning-recommendations'.freeze

    def self.config
      {
        key: 'hmc_recommended_material',
        title: 'HMC Recommended Materials',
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
      doc.css('main div.bg-white.shadow-elevated.flex.flex-col.relative').each do |node|
        material = build_material(node)
        add_material(material) if material
      rescue StandardError => e
        @messages << "Failed to parse HMC recommended material block: #{e.message}"
      end
    end

    def build_material(node)
      title = node.at_css('h3')&.text&.squish
      link = absolute_url(node.at_css('a[aria-label="read more"]')&.[]('href'))
      description = extract_description(node)

      if title.blank? || link.blank? || description.blank?
        @messages << 'Skipping HMC recommended material due to missing required fields (title/url/description)'
        return nil
      end

      OpenStruct.new(
        title:,
        url: link,
        description:
      )
    end

    def extract_description(node)
      title_node = node.at_css('h3')
      return nil unless title_node

      description_node = title_node.xpath('following-sibling::div').find do |candidate|
        text = normalized_text(candidate.text)
        text.present? && text.casecmp('read more') != 0
      end

      normalized_text(description_node&.text)
    end

    def normalized_text(text)
      text.to_s.gsub(/\s+/, ' ').strip
    end

    def absolute_url(url)
      return nil if url.blank?

      URI.join(ROOT_URL, url).to_s
    rescue URI::InvalidURIError
      url
    end
  end
end
