require 'time'
require 'nokogiri'
require 'open-uri'

module Ingestors
  # Scrapes the lecture schedule table from the DAPHNE4NFDI lecture series Indico event page
  # and turns every lecture row into a separate TeSS event. The event is hosted on the
  # HIFIS Indico instance, which is only used as the provider of the page.
  class DaphneLectureSeriesEventIngestor < Ingestor
    ROOT_URL = 'https://events.hifis.net'.freeze
    EVENTS_PATH = '/event/4397/'.freeze
    DEFAULT_TIMEZONE = 'Europe/Berlin'.freeze
    SOURCE = 'DAPHNE4NFDI'.freeze

    def self.config
      {
        key: 'daphne_lecture_series_event',
        title: 'DAPHNE Lecture Series',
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
      series = series_info(doc, url)
      tables = lecture_tables(doc)

      if tables.empty?
        @messages << 'No lecture table found on the DAPHNE event page'
        return
      end

      tables.each do |table|
        columns = column_indexes(table)
        data_rows(table).each_with_index do |row, index|
          event = build_event(row, series, columns, index)
          add_event(event) if event
        rescue StandardError => e
          @messages << "Failed to parse DAPHNE lecture row: #{e.message}"
        end
      end
    end

    def lecture_tables(doc)
      description_tables = doc.css('div[itemprop="description"] table')
      tables = description_tables.presence || doc.css('table')
      tables.select { |table| lecture_table?(table) }
    end

    def lecture_table?(table)
      header = header_cells(table)
      return false if header.blank?

      header.any? { |cell| cell.include?('date') } && header.any? { |cell| cell.include?('title') }
    end

    def header_cells(table)
      table.css('tr').first&.css('th, td')&.map { |cell| cell.text.squish.downcase }
    end

    def column_indexes(table)
      header = header_cells(table)
      {
        number: header.index { |cell| cell.include?('#') } || 0,
        date: header.index { |cell| cell.include?('date') } || 1,
        title: header.index { |cell| cell.include?('title') } || 2
      }
    end

    def data_rows(table)
      table.css('tr').drop(1).select { |row| row.css('td').any? }
    end

    def build_event(row, series, columns, index)
      cells = row.css('td')
      date = extract_date(cells[columns[:date]]&.text)
      title = cells[columns[:title]]&.text&.squish
      number = lecture_number(cells[columns[:number]]&.text, index)

      if title.blank? || date.nil?
        @messages << 'Skipping DAPHNE lecture due to missing required fields (title/date)'
        return nil
      end

      OpenStruct.new(
        title:,
        url: "#{series[:page_url]}#lecture-#{number}",
        start: time_on(date, series[:start_time], series[:timezone]),
        end: time_on(date, series[:end_time], series[:timezone]),
        timezone: series[:timezone].name,
        description: build_description(number, series),
        venue: series[:venue],
        online: series[:online],
        event_types: ['workshops_and_courses'],
        source: SOURCE
      )
    end

    def lecture_number(text, index)
      number = text.to_s.squish
      number.match?(/\A\d+\z/) ? number : (index + 1).to_s
    end

    def extract_date(text)
      match = text.to_s.match(/(\d{1,2})\.(\d{1,2})\.(\d{4})/)
      return nil unless match

      Date.new(match[3].to_i, match[2].to_i, match[1].to_i)
    rescue Date::Error
      nil
    end

    def time_on(date, (hour, minute), timezone)
      timezone.local(date.year, date.month, date.day, hour, minute)
    end

    def build_description(number, series)
      [
        "Lecture #{number} of #{series_reference(series[:title])}.",
        series[:intro],
        series[:online_note],
        "Further information and registration: #{series[:page_url]}"
      ].compact_blank.join("\n\n")
    end

    def series_reference(title)
      label = title.to_s.sub(/\Alecture series\b/i, 'lecture series')
      return label if label.match?(/\Athe\b/i)

      "the #{label}"
    end

    def series_info(doc, page_url)
      timezone = extract_timezone(doc)
      paragraphs = description_paragraphs(doc)
      venue = doc.at_css('.infoline.location .place')&.text&.squish
      start_time, end_time = extract_times(doc, timezone)

      {
        page_url:,
        title: extract_title(doc),
        intro: paragraphs.find(&:present?),
        online_note: paragraphs.find { |text| text.match?(/\bzoom\b/i) },
        venue: venue.presence,
        online: venue.to_s.match?(/\b(online|virtual|zoom|webinar|hybrid)\b/i),
        timezone:,
        start_time:,
        end_time:
      }
    end

    def extract_title(doc)
      title = doc.at_css('meta[property="og:title"]')&.[]('content')&.squish
      title.presence || doc.at_css('h1')&.text&.squish.presence || 'DAPHNE lecture series'
    end

    def extract_timezone(doc)
      name = doc.at_css('.infoline.date .timezone')&.text&.squish
      ActiveSupport::TimeZone[name.presence || DEFAULT_TIMEZONE] || ActiveSupport::TimeZone[DEFAULT_TIMEZONE]
    end

    def description_paragraphs(doc)
      node = doc.at_css('div[itemprop="description"]')
      return [] if node.nil?

      node.css('p').reject { |paragraph| paragraph.ancestors('table').any? }.map { |paragraph| paragraph.text.squish }
    end

    def extract_times(doc, timezone)
      nodes = doc.css('.infoline.date time[datetime]')
      start_at = parse_time(nodes[0]&.[]('datetime'), timezone)
      end_at = parse_time(nodes[1]&.[]('datetime'), timezone)

      [
        start_at ? [start_at.hour, start_at.min] : [9, 0],
        end_at ? [end_at.hour, end_at.min] : [17, 0]
      ]
    end

    def parse_time(value, timezone)
      return nil if value.blank?

      Time.parse(value).in_time_zone(timezone)
    rescue ArgumentError
      nil
    end
  end
end
