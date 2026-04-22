require 'nokogiri'
require 'open-uri'

module Ingestors
  class LightsourcesEventIngestor < Ingestor
    ROOT_URL = 'https://lightsources.org'.freeze
    EVENTS_PATH = '/for-users/events/'.freeze

    def self.config
      {
        key: 'lightsources_event',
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
        @messages << "Failed to parse Lightsources event block: #{e.message}"
      end
    end

    def build_event(node)
      title = node.at_css('.vsel-meta-title')&.text&.strip
      link = node.at_css('.vsel-meta-link a')&.[]('href')&.strip
      start_date, end_date = extract_dates(node)

      if title.blank? || link.blank? || start_date.nil?
        @messages << 'Skipping Lightsources event due to missing required fields (title/url/start date)'
        return nil
      end

      description = convert_event_description(node.at_css('.vsel-text'))
      location = node.at_css('.vsel-meta-location span')&.text&.squish
      classes = node['class'].to_s.split

      OpenStruct.new(
        title:,
        url: link,
        start: start_date,
        end: end_date || start_date,
        description:,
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

    def convert_event_description(description_node)
      return nil if description_node.nil?

      fragment = Nokogiri::HTML.fragment(description_node.inner_html)

      # Some event descriptions are wrapped in <code> blocks; unwrap those first.
      fragment.css('code').each { |node| node.replace(node.children) }

      # Keep link URLs, but strip other attributes so convert_description can detect HTML tags reliably.
      fragment.css('*').each do |node|
        next unless node.element?

        if node.name == 'a'
          href = node['href']
          title = node['title']
          node.attribute_nodes.each { |attr| node.remove_attribute(attr.name) }
          node['href'] = href if href.present?
          node['title'] = title if title.present?
        else
          node.attribute_nodes.each { |attr| node.remove_attribute(attr.name) }
        end
      end

      convert_description(fragment.to_html)
    end

    def map_event_types(classes)
      return ['workshops_and_courses'] if (classes & %w[workshop training training-school]).any?
      return ['meetings_and_conferences'] if (classes & %w[conference user-meeting]).any?

      []
    end
  end
end
