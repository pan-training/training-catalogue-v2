require 'nokogiri'
require 'open-uri'

module Ingestors
  class DaphneEventIngestor < Ingestor
    ROOT_URL = 'https://www.daphne4nfdi.de'.freeze
    EVENTS_PATH = '/english/86.php'.freeze

    def self.config
      {
        key: 'daphne_event',
        title: 'DAPHNE Upcoming Events',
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
      doc.css('table tbody tr').each do |row|
        event = build_event(row)
        add_event(event) if event
      rescue StandardError => e
        @messages << "Failed to parse DAPHNE event row: #{e.message}"
      end
    end

    def build_event(row)
      date_cell = row.at_css('td:first-child')
      title_cell = row.at_css('td:nth-child(2)')
      return nil if date_cell.nil? && title_cell.nil?

      start_date, end_date = extract_dates(date_cell)
      title = extract_title(title_cell)
      link = extract_link(title_cell)

      if title.blank? || link.blank? || start_date.nil?
        @messages << 'Skipping DAPHNE event due to missing required fields (title/url/start date)'
        return nil
      end

      description = extract_description(title_cell)
      event_types = map_event_types(title, description)
      online = [title, description].join(' ').match?(/\b(online|virtual|webinar|hybrid)\b/i)

      OpenStruct.new(
        title: title,
        url: link.presence || "#{ROOT_URL}/english/85.php",
        start: start_date,
        end: end_date || start_date,
        description: description,
        venue: extract_venue(title_cell),
        online: online,
        event_types: event_types,
        source: 'DAPHNE4NFDI'
      )
    end

    def extract_dates(date_cell)
      return [nil, nil] if date_cell.nil?

      text = date_cell.text.to_s.gsub(/\u00a0/, ' ').squish
      return [nil, nil] if text.blank?

      normalized = normalize_date_text(text)
      return parse_range_in_month_day(normalized) if normalized.match?(/\A[A-Za-z]+\s+\d{1,2}(?:st|nd|rd|th)?\s*-\s*\d{1,2}(?:st|nd|rd|th)?,\s*\d{4}\z/i)
      return parse_range_from_month_day(normalized) if normalized.match?(/\A\d{1,2}(?:st|nd|rd|th)?\s+to\s+\d{1,2}(?:st|nd|rd|th)?\s+of\s+[A-Za-z]+,\s*\d{4}\z/i)
      return parse_month_day_range(normalized) if normalized.match?(/\A\d{1,2}(?:st|nd|rd|th)?\s+of\s+[A-Za-z]+\s+to\s+\d{1,2}(?:st|nd|rd|th)?\s+of\s+[A-Za-z]+,\s*\d{4}\z/i)
      return parse_single_day(normalized) if normalized.match?(/\A(?:\d{1,2}(?:st|nd|rd|th)?\s+of\s+)?[A-Za-z]+\s+\d{1,2}(?:st|nd|rd|th)?,\s*\d{4}\z/i)
      return parse_single_day(normalized) if normalized.match?(/\A\d{1,2}(?:st|nd|rd|th)?\s+of\s+[A-Za-z]+\s+\d{4}\z/i)
      return parse_month_phrase(normalized) if normalized.match?(/\A(?:Early|Second half|Late)\s+(?:of\s+)?[A-Za-z]+\s+\d{4}\z/i)

      [nil, nil]
    rescue ArgumentError
      [nil, nil]
    end

    def normalize_date_text(text)
      text.to_s.gsub(/\u2013|\u2014/, '-').gsub(/\u2011|\u2012/, '-').gsub(/\s+/, ' ').squish
    end

    def parse_range_in_month_day(text)
      match = text.match(/\A([A-Za-z]+)\s+(\d{1,2})(?:st|nd|rd|th)?\s*-\s*(\d{1,2})(?:st|nd|rd|th)?,\s*(\d{4})\z/i)
      return [nil, nil] unless match

      month_name, start_day, end_day, year = match.captures
      start_date = Time.zone.local(year.to_i, Date.parse(month_name).month, start_day.to_i)
      end_date = Time.zone.local(year.to_i, Date.parse(month_name).month, end_day.to_i)
      [start_date, end_date]
    end

    def parse_range_from_month_day(text)
      match = text.match(/\A(\d{1,2})(?:st|nd|rd|th)?\s+to\s+(\d{1,2})(?:st|nd|rd|th)?\s+of\s+([A-Za-z]+),\s*(\d{4})\z/i)
      return [nil, nil] unless match

      start_day, end_day, month_name, year = match.captures
      start_date = Time.zone.local(year.to_i, Date.parse(month_name).month, start_day.to_i)
      end_date = Time.zone.local(year.to_i, Date.parse(month_name).month, end_day.to_i)
      [start_date, end_date]
    end

    def parse_month_day_range(text)
      match = text.match(/\A(\d{1,2})(?:st|nd|rd|th)?\s+of\s+([A-Za-z]+)\s+to\s+(\d{1,2})(?:st|nd|rd|th)?\s+of\s+([A-Za-z]+),\s*(\d{4})\z/i)
      return [nil, nil] unless match

      start_day, start_month, end_day, end_month, year = match.captures
      start_date = Time.zone.local(year.to_i, Date.parse(start_month).month, start_day.to_i)
      end_date = Time.zone.local(year.to_i, Date.parse(end_month).month, end_day.to_i)
      [start_date, end_date]
    end

    def parse_single_day(text)
      cleaned = text.gsub(/\b(\d{1,2})(?:st|nd|rd|th)\b/i, '\\1')
      cleaned = cleaned.gsub(/\b([A-Za-z]+)\s+(\d{1,2})\s*,\s*(\d{4})\b/, '\\1 \\2, \\3')
      parsed = Date.parse(cleaned)
      date = Time.zone.local(parsed.year, parsed.month, parsed.day)
      [date, date]
    rescue Date::Error, ArgumentError
      [nil, nil]
    end

    def parse_month_phrase(text)
      month_match = text.match(/\A(?:Early|Late|Second half)\s+(?:of\s+)?([A-Za-z]+)\s+(\d{4})\z/i)
      return [nil, nil] unless month_match

      month_name, year = month_match.captures
      month_index = Date.parse(month_name).month
      phase = text.split.first.downcase

      if phase == 'second'
        start_day = 16
        end_day = 30
      elsif phase == 'early'
        start_day = 1
        end_day = 10
      else
        start_day = 21
        end_day = 28
      end

      start_date = Time.zone.local(year.to_i, month_index, start_day)
      end_date = Time.zone.local(year.to_i, month_index, end_day)
      [start_date, end_date]
    end

    def extract_title(title_cell)
      return nil if title_cell.nil?

      title = title_cell.at_css('p strong')&.text&.squish || title_cell.at_css('strong')&.text&.squish
      title.presence || title_cell.text.to_s.gsub(/\s+/, ' ').squish
    end

    def extract_link(title_cell)
      return nil if title_cell.nil?

      link = title_cell.at_css('a')&.[]('href')
      return nil if link.blank?

      absolute_url(link)
    end

    def extract_description(title_cell)
      return nil if title_cell.nil?

      clone = title_cell.dup
      clone.css('a').remove
      text = clone.text.to_s.gsub(/\s+/, ' ').squish
      text = text.gsub(/\bMore information.*\z/i, '')
      text = text.gsub(/\bIndico page\b.*\z/i, '')
      text = text.gsub(/\bMore info\b.*\z/i, '')
      text = text.gsub(/\s+/, ' ').strip
      text.presence
    end

    def extract_venue(title_cell)
      return nil if title_cell.nil?

      clone = title_cell.dup
      clone.css('a').remove
      text = clone.text.to_s.gsub(/\s+/, ' ').squish
      return nil if text.blank?

      if text.include?(',')
        parts = text.split(',')
        return parts.last.strip if parts.length > 1
      end
      nil
    end

    def map_event_types(title, description)
      text = [title, description].compact.join(' ')
      return ['meetings_and_conferences'] if text.match?(/\b(conference|symposium|summit|meeting|workshop|school|coding buddy|conference|congress|course)\b/i)

      []
    end

    def absolute_url(url)
      return nil if url.blank?

      URI.join(ROOT_URL, url).to_s
    rescue URI::InvalidURIError
      url
    end
  end
end
