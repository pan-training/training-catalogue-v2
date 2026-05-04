require 'nokogiri'
require 'open-uri'

module Ingestors
  class HmcTrainingEventIngestor < Ingestor
    ROOT_URL = 'https://helmholtz-metadaten.de'.freeze
    EVENTS_PATH = '/hmc-trainings'.freeze

    def self.config
      {
        key: 'hmc_training_event',
        title: 'Helmholtz HMC Trainings',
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
      doc.css('main a[aria-label="read more"][href*="/events/"]').each do |link|
        event = build_event(link.parent, link)
        add_event(event) if event
      rescue StandardError => e
        @messages << "Failed to parse Helmholtz training block: #{e.message}"
      end
    end

    def build_event(node, link_node)
      title = node.at_css('h3')&.text&.squish
      link = absolute_url(link_node['href'])
      start_date, end_date = extract_dates(node)

      if title.blank? || link.blank? || start_date.nil?
        @messages << 'Skipping Helmholtz training due to missing required fields (title/url/start date)'
        return nil
      end

      description_node = content_blocks(node).second
      description = convert_description(description_node&.inner_html)
      text_for_classification = [title, description].compact.join(' ')

      OpenStruct.new(
        title:,
        url: link,
        start: start_date,
        end: end_date || start_date,
        description:,
        venue: nil,
        online: text_for_classification.match?(/\b(online|virtual|webinar|hybrid)\b/i),
        event_types: map_event_types(text_for_classification),
        source: 'Helmholtz Metadata Collaboration'
      )
    end

    def extract_dates(node)
      date_text = content_blocks(node).first&.text&.squish.to_s
      dates = date_text.scan(/\b\d{2}\.\d{2}\.\d{4}\b/)
      return [nil, nil] if dates.empty?

      start_time, end_time = date_text.match(/(\d{2}:\d{2})\s*-\s*(\d{2}:\d{2})/)&.captures.to_a
      start_date = parse_datetime(dates.first, start_time)
      end_date = parse_datetime(dates.second || dates.first, end_time)

      [start_date, end_date || start_date]
    end

    def parse_datetime(date_string, time_string = nil)
      return nil if date_string.blank?

      date = Date.strptime(date_string, '%d.%m.%Y')
      return Time.zone.local(date.year, date.month, date.day) if time_string.blank?

      hour, minute = time_string.split(':').map(&:to_i)
      Time.zone.local(date.year, date.month, date.day, hour, minute)
    rescue ArgumentError
      nil
    end

    def content_blocks(node)
      node.element_children.select { |child| child.name == 'div' }
    end

    def absolute_url(url)
      return nil if url.blank?

      URI.join(ROOT_URL, url).to_s
    rescue URI::InvalidURIError
      url
    end

    def map_event_types(text)
      return ['meetings_and_conferences'] if text.match?(/\b(conference|symposium|summit|meeting|teach)\b/i)

      ['workshops_and_courses']
    end
  end
end
