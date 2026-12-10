require 'time'
require 'nokogiri'
require 'open-uri'
require 'uri'

module Ingestors
  class Base4nfdiDemoSessionEventIngestor < Ingestor
    ROOT_URL = 'https://base4nfdi.de'.freeze
    EVENTS_PATH = '/news-events/events/demo-sessions-2026'.freeze
    DEFAULT_TIMEZONE = 'Europe/Berlin'.freeze
    SOURCE = 'Base4NFDI'.freeze
    SERIES = 'Base4NFDI Demo Sessions'.freeze
    ALT_PREFIX = 'Advertising image for Base4NFDI Demo Session with'.freeze
    ALT_PATTERN = /\A#{Regexp.escape(ALT_PREFIX)} (?<service>.+?) on (?<date>[A-Za-z]+ \d{1,2}, \d{4}), (?<start>\d{1,2}:\d{2})\s*-\s*(?<end>\d{1,2}:\d{2})(?:\s*(?<meridian>am|pm))?\.?\z/i.freeze

    def self.config
      {
        key: 'base4nfdi_demo_session',
        title: 'Base4NFDI Demo Sessions',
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
      images = doc.css("img[alt^=\"#{ALT_PREFIX}\"]")

      if images.empty?
        @messages << 'No Base4NFDI demo session images found on the page'
        return
      end

      images.each do |image|
        event = build_event(image, url)
        add_event(event) if event
      rescue StandardError => e
        @messages << "Failed to parse Base4NFDI demo session: #{e.message}"
      end
    end

    def build_event(image, page_url)
      alt = image['alt'].to_s.squish.tr('–—', '-')
      match = ALT_PATTERN.match(alt)

      unless match
        @messages << "Skipping Base4NFDI demo session due to unrecognised image alt text: #{alt}"
        return nil
      end

      service = match[:service].squish
      start_at = parse_datetime(match[:date], match[:start], match[:meridian])
      end_at = parse_datetime(match[:date], match[:end], match[:meridian])

      if service.blank? || start_at.nil? || end_at.nil?
        @messages << 'Skipping Base4NFDI demo session due to missing required fields (title/start/end)'
        return nil
      end

      row = image.ancestors('.u-layout-row').first
      session_url = "#{page_url.split('#').first}#demo-session-#{service.parameterize}-#{start_at.strftime('%Y-%m-%d')}"
      OpenStruct.new(
        title: "Base4NFDI Demo Session: #{service}",
        url: recording_url(row) || session_url,
        start: start_at,
        end: end_at,
        timezone: DEFAULT_TIMEZONE,
        description: build_description(service, row, start_at.year),
        online: true,
        event_types: ['meetings_and_conferences'],
        keywords: ['Base4NFDI', 'demo session', service].uniq,
        organizer: SOURCE,
        host_institutions: [SOURCE],
        source: SOURCE
      )
    end

    def parse_datetime(date_text, time_text, meridian)
      time = Time.parse([date_text, time_text, meridian].compact_blank.join(' '))
      timezone.local(time.year, time.month, time.day, time.hour, time.min)
    rescue ArgumentError
      nil
    end

    def timezone
      @timezone ||= ActiveSupport::TimeZone[DEFAULT_TIMEZONE]
    end

    def recording_url(row)
      return unless row

      row.css('iframe[src], a[href]').each do |node|
        id = youtube_video_id(node['src'] || node['href'])
        return "https://www.youtube.com/watch?v=#{id}" if id
      end

      nil
    end

    def youtube_video_id(url)
      uri = URI.join(ROOT_URL, url)
      return unless uri.is_a?(URI::HTTP)

      id = case uri.host&.downcase
           when 'youtu.be', 'www.youtu.be'
             uri.path.delete_prefix('/')
           when 'youtube.com', 'www.youtube.com', 'm.youtube.com'
             if uri.path == '/watch'
               URI.decode_www_form(uri.query.to_s).to_h['v']
             else
               uri.path.delete_prefix('/embed/') if uri.path.start_with?('/embed/')
             end
           when 'youtube-nocookie.com', 'www.youtube-nocookie.com'
             uri.path.delete_prefix('/embed/') if uri.path.start_with?('/embed/')
           end
      id if id&.match?(/\A[\w-]{11}\z/)
    rescue URI::InvalidURIError, ArgumentError
      nil
    end

    def build_description(service, row, year)
      [
        "Live demo session showcasing the #{service} basic service, part of the #{SERIES} #{year}.",
        'See how the service works, ask questions, and explore how it can support your needs.',
        session_status(row)
      ].compact_blank.join("\n\n")
    end

    def session_status(row)
      return nil unless row

      row.css('.u-layout-cell')
         .map { |cell| cell.text.squish }
         .reject(&:blank?)
         .find { |text| text.match?(/video|slides|recording|session|published/i) }
    end
  end
end
