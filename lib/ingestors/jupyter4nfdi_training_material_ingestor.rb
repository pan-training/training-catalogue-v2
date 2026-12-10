require 'nokogiri'
require 'open-uri'

module Ingestors
  class Jupyter4nfdiTrainingMaterialIngestor < Ingestor
    ROOT_URL = 'https://nfdi-jupyter.github.io'.freeze
    TRAINING_PATH = '/training/'.freeze
    MODULE_URL_PREFIX = 'https://nfdi-jupyter.github.io/learn-jupyter4nfdi-'.freeze
    AUTHORS = [{ name: 'Aleksandra Pawlik', orcid: '0000-0001-8418-6735' }].freeze
    LICENCE = 'CC-BY-4.0'.freeze

    def self.config
      {
        key: 'jupyter4nfdi_training_material',
        title: 'Jupyter4NFDI Training Materials',
        category: :materials,
        user_agent: 'TeSS Bot'
      }
    end

    def read(url)
      page_url = url.presence || "#{ROOT_URL}#{TRAINING_PATH}"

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
      modules = extract_modules(doc)

      if modules.empty?
        @messages << 'No Jupyter4NFDI training modules found on the page'
        return
      end

      modules.each do |module_data|
        material = build_material(module_data)
        add_material(material) if material
      rescue StandardError => e
        @messages << "Failed to parse Jupyter4NFDI training module: #{e.message}"
      end
    end

    def extract_modules(doc)
      cards = doc.css('.j4n-card-grid h3').filter_map do |heading|
        link = heading.at_css('a[href]')
        container = heading.ancestors('a.j4n-card').first
        href = [link&.[]('href'), container&.[]('href')].compact.find { |candidate| candidate.start_with?(MODULE_URL_PREFIX) }
        next unless href

        tag = container&.at_css('.j4n-tag')&.text&.squish ||
              heading.xpath('preceding-sibling::*[1]').first&.at_css('.j4n-tag')&.text&.squish
        description = container&.at_css('p')&.text&.squish ||
                      heading.xpath('following-sibling::p[1]').first&.text&.squish

        {
          title: heading.at_css('.heading-text')&.text&.squish.presence || link&.text&.squish,
          url: href,
          description:,
          tag:
        }
      end
      return cards if cards.any?

      module_table_rows(doc)
    end

    def module_table_rows(doc)
      doc.css('table tr').drop(1).filter_map do |row|
        cells = row.css('td')
        link = cells[0]&.at_css('a')
        next if cells.length < 2 || link.nil?

        {
          title: link.text.squish,
          url: link['href'],
          description: cells[1].text.squish,
          tag: nil
        }
      end
    end

    def build_material(module_data)
      title = module_data[:title]
      url = module_data[:url]
      description = module_data[:description]

      if title.blank? || url.blank? || description.blank?
        @messages << 'Skipping Jupyter4NFDI training module due to missing required fields (title/url/description)'
        return nil
      end

      OpenStruct.new(
        title:,
        url:,
        description:,
        keywords: [module_data[:tag], 'Jupyter4NFDI'].compact_blank.uniq,
        resource_type: ['module'],
        authors: AUTHORS.map(&:dup),
        licence: LICENCE
      )
    end
  end
end
