require 'nokogiri'
require 'open-uri'

module Ingestors
  class LitesourcesIngestor < Ingestor
    ROOT_URL = 'https://lightsources.org'.freeze
    EVENTS_PATH = '/for-users/events/'.freeze

    def self.config
      {
        key: 'litesources_event',
        title: 'Lightsources.org Events',
        category: :events,
        user_agent: 'TeSS Bot'
      }
    end

    def read(url)
      page_url = url.presence || "#{ROOT_URL}#{EVENTS_PATH}"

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
      doc.css('#vsel .vsel-content').each do |node|
        event = build_event(node)
        add_event(event) if event
      rescue StandardError => e
        @messages << "Failed to parse Litesources event block: #{e.message}"
      end
    end

    def build_event(node)
      title = node.at_css('.vsel-meta-title')&.text&.strip
      link = node.at_css('.vsel-meta-link a')&.[]('href')&.strip
      start_date, end_date = extract_dates(node)

      if title.blank? || link.blank? || start_date.nil?
        @messages << "Skipping Litesources event due to missing required fields (title/url/start date)"
        return nil
      end

      description_html = node.at_css('.vsel-text')&.inner_html
      location = node.at_css('.vsel-meta-location span')&.text&.squish
      classes = node['class'].to_s.split

      OpenStruct.new(
        title: title,
        url: link,
        start: start_date,
        end: end_date || start_date,
        description: convert_description(description_html),
        venue: location,
        online: location.to_s.match?(/\bonline\b/i),
        event_types: map_event_types(classes),
        source: 'Lightsources.org'
      )
    end

    def extract_dates(node)
      single_date = node.at_css('.vsel-meta-single-date span')&.text&.strip
      return [parse_date(single_date), parse_date(single_date)] if single_date.present?

      start_date = node.at_css('.vsel-meta-start-date span')&.text&.strip
      end_date = node.at_css('.vsel-meta-end-date span')&.text&.strip
      [parse_date(start_date), parse_date(end_date) || parse_date(start_date)]
    end

    def parse_date(date_string)
      return nil if date_string.blank?

      Time.zone.parse(date_string)
    rescue ArgumentError
      nil
    end

    def map_event_types(classes)
      return ['workshops_and_courses'] if (classes & %w[workshop training training-school]).any?
      return ['meetings_and_conferences'] if (classes & %w[conference user-meeting]).any?

      []
    end
  end
end